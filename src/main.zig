const builtin = @import("builtin");
const std = @import("std");
const glfw = @import("mach-glfw");
const gl = @import("gl");
const zstbi = @import("zstbi");
const gltf = @import("GltfParser.zig");
const geo = @import("geometry.zig");
const Vec3 = geo.Vec3(f32);
const Quat = geo.Quat(f32);
const Animation = @import("Animation.zig");
const Camera = @import("Camera.zig");
const Framebuffer = @import("Framebuffer.zig");
const Material = @import("Material.zig");
const Mesh = @import("Mesh.zig");
const Model = @import("Model.zig");
const Node = @import("Node.zig");
const Ibl = @import("ibl.zig");
const Texture = @import("Texture.zig");
const Transform = @import("Transform.zig");
const Resources = @import("Resources.zig");
const Scene = @import("Scene.zig");
const Shaders = @import("Shaders.zig");

const glfw_log = std.log.scoped(.glfw);
pub const gl_log = std.log.scoped(.gl);

const INITIAL_WIDTH = 640;
const INITIAL_HEIGHT = 480;
const WINDOW_TITLE = "PV112 project";

// Holds function pointers to OpenGL functions
// The structure is huge, so we store it in global memory
var procs: gl.ProcTable = undefined;

// The root application object
const Context = @This();

pressed_keys: packed struct {
    w: bool,
    a: bool,
    s: bool,
    d: bool,
},
move_dir: Vec3,
camera: Camera,
last_mouse_pos: geo.Vec2(f32),
mouse_pos: geo.Vec2(f32),

fn glfwErrorCallback(error_code: glfw.ErrorCode, description: [:0]const u8) void {
    glfw_log.err("{}: {s}\n", .{ error_code, description });
}

fn onFramebufferResize(window: glfw.Window, width: u32, height: u32) void {
    const context = window.getUserPointer(Context).?;
    context.camera.framebuffer.resize(width, height);
}

fn onKey(window: glfw.Window, key: glfw.Key, scancode: i32, action: glfw.Action, mods: glfw.Mods) void {
    _ = scancode;
    _ = mods;
    const context = window.getUserPointer(Context).?;
    switch (key) {
        .w => context.pressed_keys.w = (action != .release),
        .a => context.pressed_keys.a = (action != .release),
        .s => context.pressed_keys.s = (action != .release),
        .d => context.pressed_keys.d = (action != .release),
        else => {},
    }
    var dir: Vec3 = .init(.{ 0, 0, 0 });
    if (context.pressed_keys.w) dir.mem[2] -= 1;
    if (context.pressed_keys.s) dir.mem[2] += 1;
    if (context.pressed_keys.a) dir.mem[0] -= 1;
    if (context.pressed_keys.d) dir.mem[0] += 1;
    if (dir.lenSq() != 0) {
        context.move_dir = dir.normalized();
    } else {
        context.move_dir = dir;
    }
}

fn onMouse(window: glfw.Window, mx: f64, my: f64) void {
    const imc = window.getInputModeCursor();
    if (imc != .captured) return;

    const context = window.getUserPointer(Context).?;
    const width: f64 = @floatFromInt(context.camera.framebuffer.width);
    const height: f64 = @floatFromInt(context.camera.framebuffer.height);

    var m = @Vector(2, f64){ mx, my };
    var teleport = @Vector(2, f64){ 0, 0 };
    if (m[0] > width - 2) {
        teleport[0] = 2 - width;
    } else if (m[0] < 1.0) {
        teleport[0] = width - 2;
    }
    if (m[1] > height - 2) {
        teleport[1] = 2 - height;
    } else if (m[1] < 1.0) {
        teleport[1] = height - 2;
    }
    if (teleport[0] != 0 or teleport[1] != 0) {
        m += teleport;
        window.setCursorPos(m[0], m[1]);
    }

    const mf: @Vector(2, f32) = @floatCast(m);
    const tf: @Vector(2, f32) = @floatCast(teleport);
    context.last_mouse_pos.set(context.mouse_pos.vec() + tf);
    context.mouse_pos.set(mf);
}

fn onClick(window: glfw.Window, button: glfw.MouseButton, action: glfw.Action, mods: glfw.Mods) void {
    const context = window.getUserPointer(Context).?;
    _ = mods;
    if (button == .left) {
        if (action == .release) {
            window.setInputModeCursor(.normal);
        } else {
            window.setInputModeCursor(.captured);
            const cursor_pos = window.getCursorPos();
            const m = @Vector(2, f64){ cursor_pos.xpos, cursor_pos.ypos };
            const mf: @Vector(2, f32) = @floatCast(m);
            context.mouse_pos.set(mf);
            context.last_mouse_pos.set(mf);
        }
    }
}

fn onGlDebugMessage(src: gl.@"enum", @"type": gl.@"enum", id: gl.uint, severity: gl.@"enum", length: gl.sizei, message: [*:0]const gl.char, userparam: ?*const anyopaque) callconv(if (builtin.os.tag == .windows) .winapi else .c) void {
    _ = src;
    _ = id;
    _ = @"type";
    _ = userparam;
    if (severity != gl.DEBUG_SEVERITY_NOTIFICATION) {
        std.io.getStdOut().writer().print("GL DEBUG: {s}\n", .{message[0..@intCast(length)]}) catch unreachable;
    }
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer if (gpa.deinit() != .ok) @panic("memory leaked");
    const allocator = gpa.allocator();

    var context: Context = .{
        .pressed_keys = .{
            .w = false,
            .a = false,
            .s = false,
            .d = false,
        },
        .move_dir = Vec3.init(.{ 0, 0, 0 }),
        .mouse_pos = geo.Vec2(f32).init(.{ 0, 0 }),
        .last_mouse_pos = geo.Vec2(f32).init(.{ 0, 0 }),
        .camera = .{ .framebuffer = Framebuffer.screen() },
    };

    glfw.setErrorCallback(glfwErrorCallback);
    if (!glfw.init(.{})) {
        glfw_log.err("failed to initialize: {?s}", .{glfw.getErrorString()});
        return error.GlfwInitFailed;
    }
    defer glfw.terminate();

    // CREATE WINDOW
    const window = glfw.Window.create(INITIAL_WIDTH, INITIAL_HEIGHT, WINDOW_TITLE, null, null, .{
        .context_version_major = gl.info.version_major,
        .context_version_minor = gl.info.version_minor,
        .opengl_profile = .opengl_core_profile,
        .opengl_forward_compat = true,
        .context_debug = builtin.mode == .Debug,
        .samples = 2,
    }) orelse return error.GlfwWindowCreationFailed;
    defer window.destroy();
    window.setUserPointer(&context);
    window.setFramebufferSizeCallback(onFramebufferResize);
    window.setKeyCallback(onKey);
    window.setCursorPosCallback(onMouse);
    window.setMouseButtonCallback(onClick);

    glfw.makeContextCurrent(window);
    defer glfw.makeContextCurrent(null);

    // ENABLE VSYNC
    glfw.swapInterval(1);

    if (!procs.init(glfw.getProcAddress)) {
        gl_log.err("failed to initialize", .{});
        return error.GlInitFailed;
    }

    gl.makeProcTableCurrent(&procs);
    defer gl.makeProcTableCurrent(null);

    if (builtin.mode == .Debug) {
        gl.DebugMessageCallback(&onGlDebugMessage, null);
    }

    const stdout = std.io.getStdOut().writer();

    // INITIALIZE ZSTBI LIBRARY
    zstbi.init(allocator);
    defer zstbi.deinit();

    // SHADER CACHE
    defer Shaders.deleteCache(allocator);

    // LOAD MODELS, CREATE SCENE
    try stdout.print("LOADING MODELS...\n", .{});
    var scene: Scene = undefined;
    {
        scene.root_nodes = try allocator.alloc(*Node, 8);
        errdefer allocator.free(scene.root_nodes);
        scene.resources = try allocator.create(Resources);
        scene.resources.* = .{};
        scene.resources.nodes = try allocator.alloc(Node, 8);
        for (scene.root_nodes, scene.resources.nodes) |*root, *n| {
            n.* = .{};
            root.* = n;
        }
        var i: usize = 0;
        errdefer scene.resources.deinit(allocator);
        {
            var s = try gltf.loadFromGltfFile(allocator, "res/mandarin/MandarinOrange.gltf");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 15, 15, 15 });
            scene.root_nodes[i].local_transform.setPosition(.{ 1, -0.1, 0 });
            scene.root_nodes[i].local_transform.setRotation(.eulerAngles(1.4, 1.2, 2.4));
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/DiffuseTransmissionPlant.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setPosition(.{ 0, -0.11, 0 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/table.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setPosition(.{ 0, -2, 0 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/WaterBottle.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 2.5, 2.5, 2.5 });
            scene.root_nodes[i].local_transform.setPosition(.{ 0.7, 0.2, 0.5 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/DiffuseTransmissionTeacup.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 2, 2, 2 });
            scene.root_nodes[i].local_transform.setPosition(.{ -0.7, -0.11, 0 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/newspaper.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 0.04, 0.04, 0.04 });
            scene.root_nodes[i].local_transform.setPosition(.{ -0.5, -0.1, -0.6 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/mobile_phone.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 2, 2, 2 });
            scene.root_nodes[i].local_transform.rotateBy(.eulerAngles(0, 1.6, 0));
            scene.root_nodes[i].local_transform.setPosition(.{ 0.4, -0.1, 0.5 });
            i += 1;
        }
        {
            var s = try gltf.loadFromGlbFile(allocator, "res/spoon.glb");
            try s.embed(&scene, scene.root_nodes[i]);
            scene.root_nodes[i].local_transform.setScale(.{ 0.0016, 0.0016, 0.0016 });
            scene.root_nodes[i].local_transform.rotateBy(.eulerAngles(2.4, -1.6, 0.35));
            scene.root_nodes[i].local_transform.setPosition(.{ -0.7, -0.1, 0.2 });
            i += 1;
        }
    }

    defer scene.deinit(allocator);

    // HDR ENVIRONMENT
    try stdout.print("PREPROCESSING IBL MAPS...\n", .{});
    var ibl = try Ibl.fromHdr(allocator, "res/skybox/foyer.hdr");
    defer ibl.deinit(allocator);

    // SKYBOX
    try stdout.print("CREATING SKYBOX...\n", .{});
    var skybox_mesh = try @import("cube.zig").initMesh(allocator);
    defer skybox_mesh.deinit(allocator);
    const skybox_shaders = try Shaders.init(allocator, .{
        .path_vert = "res/shaders/skybox-vert.glsl",
        .path_frag = "res/shaders/skybox-frag.glsl",
        .defines = .{},
    });
    gl.Enable(gl.TEXTURE_CUBE_MAP_SEAMLESS);

    // DEFAULT SAMPLER
    var samplers: [1]gl.uint = undefined;
    gl.CreateSamplers(1, &samplers);
    defer gl.DeleteSamplers(1, &samplers);
    const sampler = samplers[0];
    gl.SamplerParameteri(sampler, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    gl.SamplerParameteri(sampler, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.BindSampler(0, sampler);
    gl.BindSampler(1, sampler);
    gl.BindSampler(2, sampler);
    gl.BindSampler(3, sampler);

    // RENDERING
    try stdout.print("STARTING EVENT LOOP...\n", .{});
    gl.ClearColor(0.1, 0.1, 0.1, 1);
    gl.Enable(gl.DEPTH_TEST);
    gl.Enable(gl.CULL_FACE);

    context.camera.framebuffer.resize(INITIAL_WIDTH, INITIAL_HEIGHT);
    context.camera.transform.setPosition(.{ 0, 0, 2 });

    var yaw: f32 = 0.0;
    var pitch: f32 = 0.0;

    var timer: std.time.Timer = try .start();
    var last_time: f64 = @floatFromInt(timer.read());
    var frame: usize = 0;

    main_loop: while (true) {
        glfw.pollEvents();
        if (window.shouldClose()) break :main_loop;

        frame += 1;
        const new_time: f64 = @floatFromInt(timer.read());
        if (frame % 60 == 0) {
            try stdout.print("FPS: {d:.2}\n", .{std.time.ns_per_s / (new_time - last_time)});
        }
        last_time = new_time;

        if (context.camera.framebuffer.resized) {
            context.camera.framebuffer.resized = false;
            context.camera.framebuffer.setViewport();
            context.camera.invalidateProj();
        }

        const move = blk: {
            const r = context.camera.right().scale(context.move_dir.mem[0]);
            const f = context.camera.forward().scale(context.move_dir.mem[2]);
            break :blk r.add(f);
        };

        context.camera.transform.moveBy(move.scale(0.01));

        const mouse_delta = context.mouse_pos.vec() - context.last_mouse_pos.vec();
        yaw -= mouse_delta[0] * 0.005;
        pitch = std.math.clamp(
            pitch - mouse_delta[1] * 0.005,
            -std.math.pi / 2.0,
            std.math.pi / 2.0,
        );
        context.camera.transform.setRotation(.eulerAngles(yaw, pitch, 0));
        context.camera.invalidateView();
        context.last_mouse_pos.set(context.mouse_pos);

        const time_ns: f64 = @floatFromInt(timer.read());
        const time_s: f32 = @floatCast(time_ns / std.time.ns_per_s);

        scene.animate(time_s);

        gl.Clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        gl.DepthFunc(gl.LESS);
        ibl.use();
        try scene.draw(allocator, &context.camera);

        { // SKYBOX
            gl.DepthFunc(gl.LEQUAL);
            var skybox_transform = Transform{};
            skybox_transform.position = context.camera.transform.position;
            const model_matrix = skybox_transform.modelMatrix();
            const mvp = context.camera.viewProj().mul(model_matrix);
            const vao = try skybox_mesh.getBuffers(allocator, &.{"POSITION"});
            vao.use();
            skybox_shaders.use();
            ibl.environment.getBuffer().use(0);
            gl.ProgramUniformMatrix4fv(skybox_shaders.program, 0, 1, gl.FALSE, @ptrCast(&mvp.cols));
            const indices = skybox_mesh.indices;
            gl.DrawElements(gl.TRIANGLES, @intCast(indices.count()), indices.glType(), 0);
        }

        window.swapBuffers();
    }
}
