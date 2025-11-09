const std = @import("std");
const gl = @import("gl");
const zstbi = @import("zstbi");
const cube = @import("cube.zig");
const geo = @import("geometry.zig");
const Quat = geo.Quat(f32);
const Mat4x4 = geo.Mat4x4(f32);
const Camera = @import("Camera.zig");
const Framebuffer = @import("Framebuffer.zig");
const Mesh = @import("Mesh.zig");
const Shaders = @import("Shaders.zig");
const Texture = @import("Texture.zig");

const Ibl = @This();

environment: Texture,
diff_irradiance: Texture,
spec_prefilter: Texture,
spec_brdf: Texture,
sampler: gl.uint,

pub fn loadHdr(allocator: std.mem.Allocator, path: [:0]const u8) !Texture {
    zstbi.setFlipVerticallyOnLoad(true);
    var image = try zstbi.Image.loadFromFile(path, 0);
    zstbi.setFlipVerticallyOnLoad(false);
    return Texture.fromImages(allocator, &.{&image}, .@"2d", false);
}

pub fn use(self: *Ibl) void {
    gl.BindSampler(5, self.sampler);
    self.diff_irradiance.getBuffer().use(5);
    gl.BindSampler(6, self.sampler);
    self.spec_prefilter.getBuffer().use(6);
    gl.BindSampler(7, self.sampler);
    self.spec_brdf.getBuffer().use(7);
}

pub fn deinit(self: *Ibl, allocator: std.mem.Allocator) void {
    self.environment.deinit(allocator);
    self.diff_irradiance.deinit(allocator);
    self.spec_prefilter.deinit(allocator);
    self.spec_brdf.deinit(allocator);
    var samplers = [1]gl.uint{self.sampler};
    gl.DeleteSamplers(1, &samplers);
}

pub fn fromHdr(allocator: std.mem.Allocator, path: [:0]const u8) !Ibl {
    try std.io.getStdOut().writer().print("LOADING HDR MAP...\n", .{});
    var hdr = try loadHdr(allocator, path);
    defer hdr.deinit(allocator);

    // Setup FBO for offscreen cubemap render
    var framebuffer = Framebuffer.init();
    defer framebuffer.deinit();
    framebuffer.resize(1024, 1024);
    framebuffer.setViewport();
    framebuffer.use();

    // Setup cube mesh for cubemap render
    var mesh = try cube.initMesh(allocator);
    defer mesh.deinit(allocator);
    const vao = try mesh.getBuffers(allocator, &.{"POSITION"});
    vao.use();

    // Sampler for HDR textures
    var samplers: [1]gl.uint = undefined;
    gl.CreateSamplers(samplers.len, &samplers);
    errdefer gl.DeleteSamplers(samplers.len, &samplers);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_WRAP_R, gl.CLAMP_TO_EDGE);
    gl.BindSampler(0, samplers[0]);
    gl.BindSampler(0, 0);

    // Interpolate across cubemap faces
    gl.Enable(gl.TEXTURE_CUBE_MAP_SEAMLESS);

    // Convert equirectangular map to a cubemap
    try std.io.getStdOut().writer().print("CONVERTING EQUIRECTANGULAR MAP TO CUBEMAP...\n", .{});
    var environment = Texture{
        .texture_type = .cubemap,
        .width = framebuffer.width,
        .height = framebuffer.height,
        .mipmaps = std.math.log2(framebuffer.width) + 1,
        .pixel_format = .rgb16f,
        .srgb = false,
        .bytes = &.{},
    };
    const equirectangular_shaders = try Shaders.init(allocator, .{
        .path_vert = "res/shaders/cube-vert.glsl",
        .path_frag = "res/shaders/equirectangular-frag.glsl",
        .defines = .{},
    });
    hdr.getBuffer().use(0);
    const env_buf = environment.getBufferWithoutMipmapGen();
    try renderIntoCubemap(allocator, &framebuffer, &environment, equirectangular_shaders, &mesh, 0);

    // Generate mipmaps for environment
    env_buf.genMipmaps();
    gl.TextureParameteri(env_buf.handle, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    gl.SamplerParameteri(samplers[0], gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);

    // Compute diffuse irradiance from environment
    try std.io.getStdOut().writer().print("COMPUTING DIFFUSE IRRADIANCE MAP...\n", .{});
    framebuffer.resize(32, 32);
    framebuffer.setViewport();
    var diff_irradiance = Texture{
        .texture_type = .cubemap,
        .width = framebuffer.width,
        .height = framebuffer.height,
        .mipmaps = 1,
        .pixel_format = .rgb16f,
        .srgb = false,
        .bytes = &.{},
    };
    const irradiance_shaders = try Shaders.init(allocator, .{
        .path_vert = "res/shaders/cube-vert.glsl",
        .path_frag = "res/shaders/irradiance-frag.glsl",
        .defines = .{},
    });
    environment.getBuffer().use(0);
    try renderIntoCubemap(allocator, &framebuffer, &diff_irradiance, irradiance_shaders, &mesh, 0);

    // Compute specular prefiltered map from environment
    try std.io.getStdOut().writer().print("PREFILTERING FOR SPECULAR REFLECTIONS...\n", .{});
    var spec_prefilter = Texture{
        .texture_type = .cubemap,
        .width = 128,
        .height = 128,
        .mipmaps = 5,
        .pixel_format = .rgb16f,
        .srgb = false,
        .bytes = &.{},
    };
    const prefilter_shaders = try Shaders.init(allocator, .{
        .path_vert = "res/shaders/cube-vert.glsl",
        .path_frag = "res/shaders/prefilter-frag.glsl",
        .defines = .{},
    });

    for (0..spec_prefilter.mipmaps) |mip_level| {
        const size = spec_prefilter.width >> @truncate(mip_level);
        framebuffer.resize(size, size);
        framebuffer.setViewport();

        const max_roughness: f32 = @floatFromInt(spec_prefilter.mipmaps - 1);
        const roughness = @as(f32, @floatFromInt(mip_level)) / max_roughness;
        gl.ProgramUniform1f(prefilter_shaders.program, 1, roughness);
        gl.ProgramUniform1f(prefilter_shaders.program, 2, @floatFromInt(size));
        try renderIntoCubemap(allocator, &framebuffer, &spec_prefilter, prefilter_shaders, &mesh, @intCast(mip_level));
    }

    // Compute specular BRDF LUT from environment
    try std.io.getStdOut().writer().print("COMPUTING BRDF LUT...\n", .{});
    framebuffer.resize(512, 512);
    framebuffer.setViewport();
    var spec_brdf = Texture{
        .texture_type = .@"2d",
        .width = framebuffer.width,
        .height = framebuffer.height,
        .mipmaps = 1,
        .pixel_format = .rg16f,
        .srgb = false,
        .bytes = &.{},
    };
    const brdf_shaders = try Shaders.init(allocator, .{
        .path_vert = "res/shaders/cube-vert.glsl",
        .path_frag = "res/shaders/integrate-brdf-frag.glsl",
        .defines = .{},
    });
    try framebuffer.attach(allocator, &.{
        .{ .attachment_point = .color0, .texture = &spec_brdf, .mipmap = 0 },
    });
    var quad = try @import("quad.zig").initMesh(allocator);
    defer quad.deinit(allocator);
    const quad_vao = try quad.getBuffers(allocator, &.{"POSITION"});
    quad_vao.use();
    var mvp = Mat4x4.identity();
    gl.ProgramUniformMatrix4fv(brdf_shaders.program, 0, 1, gl.FALSE, @ptrCast(&mvp.cols));
    brdf_shaders.use();
    const indices = quad.indices;

    gl.Clear(gl.COLOR_BUFFER_BIT);
    gl.DrawElements(gl.TRIANGLES, @intCast(indices.count()), indices.glType(), 0);
    return .{
        .environment = environment,
        .diff_irradiance = diff_irradiance,
        .spec_prefilter = spec_prefilter,
        .spec_brdf = spec_brdf,
        .sampler = samplers[0],
    };
}

fn renderIntoCubemap(allocator: std.mem.Allocator, framebuffer: *Framebuffer, cubemap: *Texture, shaders: Shaders, mesh: *Mesh, mip_level: u32) !void {
    const pi = std.math.pi;
    var camera = Camera{ .framebuffer = framebuffer.*, .fov = pi / 2.0 };

    // right, left, top, bottom, front, back
    const rotations = comptime blk: {
        const yaws = [6]f32{ pi / 2.0, -pi / 2.0, pi, pi, pi, 0 };
        const pitches = [6]f32{ 0, 0, -pi / 2.0, pi / 2.0, 0, 0 };
        var res: [6]Quat = undefined;
        for (yaws, pitches, &res) |y, p, *q| {
            q.* = Quat.eulerAngles(y, p, pi);
        }
        break :blk res;
    };

    shaders.use();

    // Render from all 6 sides
    for (rotations, 0..) |quat, side| {
        try framebuffer.attach(allocator, &.{
            .{ .attachment_point = .color0, .texture = cubemap, .mipmap = mip_level, .layer = @intCast(side) },
        });

        camera.transform.setRotation(quat);
        camera.invalidateView();
        const mvp = camera.viewProj();
        gl.ProgramUniformMatrix4fv(shaders.program, 0, 1, gl.FALSE, @ptrCast(&mvp.cols));

        gl.Clear(gl.COLOR_BUFFER_BIT);

        const indices = mesh.indices;
        gl.DrawElements(gl.TRIANGLES, @intCast(indices.count()), indices.glType(), 0);
    }
}
