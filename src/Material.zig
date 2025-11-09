const std = @import("std");
const gl = @import("gl");
const geo = @import("geometry.zig");
const util = @import("util.zig");
const Color = geo.Vec3(f32);
const ColorA = geo.Vec4(f32);
const Cache = @import("cache.zig").Cache;
const Mesh = @import("Mesh.zig");
const Shaders = @import("Shaders.zig");
const Texture = @import("Texture.zig");
const Transform = @import("Transform.zig");

const Material = @This();

pub const PBR_BASE = Material{
    .params = .{ .pbr = .{} },
};

pub const Pbr = struct {
    base_color_factor: Color = .init(.{ 1, 1, 1 }),
    base_color: ?*Texture = null,
    metallic_factor: f32 = 1.0,
    roughness_factor: f32 = 1.0,
    metallic_roughness: ?*Texture = null,
    diffuse_transmission: ?struct {
        strength: ?*Texture = null,
        color: ?*Texture = null,
        factor: ColorA = .init(.{ 1, 1, 1, 0 }),
    } = null,
};

pub const Params = union(enum) {
    pbr: Pbr,
    // TODO: Add Disney principled shader
};

normal_map: ?*Texture = null,
normal_map_scale: f32 = 1,
occlusion: ?*Texture = null,
emissive: ?*Texture = null,
emissive_factor: Color = .init(.{ 0, 0, 0 }),
params: Params,
shaders_config: Cache(struct {
    value: Shaders.Config,
    pub fn recompute(self: *const Material, mesh: *const Mesh, lights: [3]usize) Shaders.Config {
        var defines = Shaders.Defines{};
        if (lights[0] > 0) {
            defines.NUM_LIGHTS_DIRECTIONAL = lights[0];
        }
        if (lights[1] > 0) {
            defines.NUM_LIGHTS_POINT = lights[1];
        }
        if (lights[2] > 0) {
            defines.NUM_LIGHTS_SPOT = lights[2];
        }
        defines.HAS_TEXCOORD = mesh.hasAttribute("TEXCOORD_0");
        defines.HAS_VERTEX_COLOR = mesh.hasAttribute("COLOR_0");
        defines.HAS_NORMAL_MAP = self.normal_map != null;
        defines.HAS_OCCLUSION = self.occlusion != null;
        defines.HAS_EMISSIVE = self.emissive != null;
        switch (self.params) {
            .pbr => |pbr| {
                defines.HAS_BASE_COLOR = pbr.base_color != null;
                defines.HAS_METALLIC_ROUGHNESS = pbr.metallic_roughness != null;
                if (pbr.diffuse_transmission) |dt| {
                    defines.HAS_DIFFUSE_TRANSMISSION = true;
                    defines.HAS_DIFFUSE_TRANSMISSION_STRENGTH = dt.strength != null;
                    defines.HAS_DIFFUSE_TRANSMISSION_COLOR = dt.color != null;
                }
                return .{
                    .path_vert = "res/shaders/vert.glsl",
                    .path_frag = "res/shaders/frag-gltf.glsl",
                    .defines = defines,
                };
            },
        }
    }
}) = .{},

pub fn getShaders(self: *Material, allocator: std.mem.Allocator, mesh: *const Mesh, lights: [3]usize) !Shaders {
    return self.shaders_config.get(.{ self, mesh, lights }).get(allocator);
}

pub fn deinit(self: *Material, allocator: std.mem.Allocator) void {
    _ = self;
    _ = allocator;
}

pub fn use(self: *Material, allocator: std.mem.Allocator) !void {
    if (!self.shaders_config.valid) {
        return error.ShadersNotLoaded;
    }
    const shaders = try self.shaders_config.value.get(allocator);
    const program = shaders.program;
    if (self.normal_map) |tex| {
        tex.getBuffer().use(1);
        gl.ProgramUniform1f(program, 4, self.normal_map_scale);
    } else {
        gl.BindTextureUnit(1, 0);
    }
    if (self.occlusion) |tex| {
        tex.getBuffer().use(3);
    } else {
        gl.BindTextureUnit(3, 0);
    }
    if (self.emissive) |tex| {
        tex.getBuffer().use(4);
    } else {
        gl.BindTextureUnit(4, 0);
    }
    gl.ProgramUniform3fv(program, 5, 1, &self.emissive_factor.mem);
    switch (self.params) {
        .pbr => |*pbr| {
            if (pbr.base_color) |tex| {
                tex.getBuffer().use(0);
            } else {
                gl.BindTextureUnit(0, 0);
            }
            if (pbr.metallic_roughness) |tex| {
                tex.getBuffer().use(2);
            } else {
                gl.BindTextureUnit(2, 0);
            }
            gl.ProgramUniform3fv(program, 6, 1, &pbr.base_color_factor.mem);
            gl.ProgramUniform1f(program, 7, pbr.metallic_factor);
            gl.ProgramUniform1f(program, 8, pbr.roughness_factor);
            if (pbr.diffuse_transmission) |*dt| {
                if (dt.strength) |tex| {
                    tex.getBuffer().use(8);
                } else {
                    gl.BindTextureUnit(8, 0);
                }
                if (dt.color) |tex| {
                    tex.getBuffer().use(9);
                } else {
                    gl.BindTextureUnit(9, 0);
                }
                gl.ProgramUniform4fv(program, 9, 1, &dt.factor.mem);
            }
        },
    }
}
