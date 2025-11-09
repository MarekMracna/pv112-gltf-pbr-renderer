const std = @import("std");
const gl = @import("gl");
const gl_log = @import("root").gl_log;

/// Represents a linked GLSL program
const Shaders = @This();

pub const Defines = struct {
    HAS_TEXCOORD: bool = false,
    HAS_VERTEX_COLOR: bool = false,
    HAS_BASE_COLOR: bool = false,
    HAS_NORMAL_MAP: bool = false,
    HAS_METALLIC_ROUGHNESS: bool = false,
    HAS_OCCLUSION: bool = false,
    HAS_EMISSIVE: bool = false,
    HAS_DIFFUSE_TRANSMISSION: bool = false,
    HAS_DIFFUSE_TRANSMISSION_STRENGTH: bool = false,
    HAS_DIFFUSE_TRANSMISSION_COLOR: bool = false,
    NUM_LIGHTS_DIRECTIONAL: ?usize = null,
    NUM_LIGHTS_POINT: ?usize = null,
    NUM_LIGHTS_SPOT: ?usize = null,
    pub fn enabledFields(self: @This()) usize {
        var enabled: usize = 0;
        const fields = comptime std.meta.fields(@This());
        inline for (fields) |field| {
            if (field.type == bool) {
                if (@field(self, field.name)) {
                    enabled += 1;
                }
            } else {
                if (@field(self, field.name) != null) {
                    enabled += 1;
                }
            }
        }
        return enabled;
    }
};

pub const Config = struct {
    defines: Defines,
    path_vert: []const u8,
    path_frag: []const u8,
    pub fn get(config: Config, allocator: std.mem.Allocator) !Shaders {
        return init(allocator, config);
    }
};

const CacheHashContext = struct {
    pub fn hash(ctx: CacheHashContext, key: Config) u64 {
        _ = ctx;
        const h = std.hash.Wyhash.hash;
        var r = h(0, std.mem.asBytes(&key.defines));
        r = h(r, key.path_vert);
        return h(r, key.path_frag);
    }
    pub fn eql(ctx: CacheHashContext, a: Config, b: Config) bool {
        _ = ctx;
        return std.meta.eql(a.defines, b.defines) and std.mem.eql(u8, a.path_vert, b.path_vert) and std.mem.eql(u8, a.path_frag, b.path_frag);
    }
};

// TODO: Cache compilation units separately
var cache: std.HashMapUnmanaged(Config, Shaders, CacheHashContext, std.hash_map.default_max_load_percentage) = .{};

pub fn deleteCache(allocator: std.mem.Allocator) void {
    var it = cache.iterator();
    while (it.next()) |kv| {
        const shader = kv.value_ptr;
        shader.deinit();
    }
    cache.deinit(allocator);
}

program: gl.uint,
vertex: gl.uint,
fragment: gl.uint,

pub const ShaderType = enum(gl.uint) {
    vertex = gl.VERTEX_SHADER,
    fragment = gl.FRAGMENT_SHADER,
};

fn loadFile(allocator: std.mem.Allocator, path: []const u8) ![]const u8 {
    return std.fs.cwd().readFileAlloc(allocator, path, std.math.maxInt(usize));
}

fn compileShader(allocator: std.mem.Allocator, source: []const u8, shader_type: ShaderType, defines: Defines) !gl.uint {
    const handle = gl.CreateShader(@intFromEnum(shader_type));
    errdefer gl.DeleteShader(handle);

    var string_arena = std.heap.ArenaAllocator.init(allocator);
    defer string_arena.deinit();
    const arena = string_arena.allocator();

    // NOTE: We generate the shader source by concatenating the version directive,
    //       preprocessor defines and the actual source
    const defines_len = defines.enabledFields();
    const parts = try arena.alloc([*]const u8, 2 + defines_len);
    const lengths = try arena.alloc(c_int, 2 + defines_len);
    const VERSION = "#version 450\n";
    parts[0] = VERSION;
    lengths[0] = VERSION.len;

    const fields = std.meta.fields(Defines);
    var i: usize = 0;
    inline for (fields) |field| {
        if (field.type == bool) {
            if (@field(defines, field.name)) {
                const p = "#define " ++ field.name ++ "\n";
                // NOTE: We can take the address, since the string will be in static storage
                parts[i + 1] = p.ptr;
                lengths[i + 1] = @intCast(p.len);
                i += 1;
            }
        } else {
            if (@field(defines, field.name)) |value| {
                const p = try std.fmt.allocPrint(arena, "#define {s} {}\n", .{ field.name, value });
                parts[i + 1] = p.ptr;
                lengths[i + 1] = @intCast(p.len);
                i += 1;
            }
        }
    }

    parts[parts.len - 1] = source.ptr;
    lengths[lengths.len - 1] = @intCast(source.len);

    gl.ShaderSource(handle, @intCast(parts.len), parts.ptr, lengths.ptr);
    gl.CompileShader(handle);
    var success: c_int = gl.TRUE;
    var info_log_buf: [512:0]u8 = undefined;
    gl.GetShaderiv(handle, gl.COMPILE_STATUS, &success);
    if (success == gl.FALSE) {
        gl.GetShaderInfoLog(handle, info_log_buf.len, null, &info_log_buf);
        gl_log.err("{s} shader: {s}", .{ @tagName(shader_type), std.mem.sliceTo(&info_log_buf, 0) });
        return error.ShaderCompilationFailed;
    }
    return handle;
}

pub fn init(allocator: std.mem.Allocator, config: Config) !Shaders {
    if (cache.get(config)) |shaders| {
        return shaders;
    }

    const prog = gl.CreateProgram();
    errdefer gl.DeleteProgram(prog);

    const source_vert = try loadFile(allocator, config.path_vert);
    defer allocator.free(source_vert);

    const vert = try compileShader(allocator, source_vert, .vertex, config.defines);
    errdefer gl.DeleteShader(vert);

    gl.AttachShader(prog, vert);

    const source_frag = try loadFile(allocator, config.path_frag);
    defer allocator.free(source_frag);

    const frag = try compileShader(allocator, source_frag, .fragment, config.defines);
    errdefer gl.DeleteShader(frag);
    gl.AttachShader(prog, frag);

    gl.LinkProgram(prog);

    var success: c_int = gl.TRUE;
    var info_log_buf: [512:0]u8 = undefined;
    gl.GetProgramiv(prog, gl.LINK_STATUS, &success);
    if (success == gl.FALSE) {
        gl.GetProgramInfoLog(prog, info_log_buf.len, null, &info_log_buf);
        gl_log.err("program: {s}", .{std.mem.sliceTo(&info_log_buf, 0)});
        return error.ShaderLinkingFailed;
    }

    const shaders = Shaders{
        .vertex = vert,
        .fragment = frag,
        .program = prog,
    };

    try cache.putNoClobber(allocator, config, shaders);

    return shaders;
}

pub fn deinit(self: Shaders) void {
    gl.DeleteProgram(self.program);
    gl.DeleteShader(self.vertex);
    gl.DeleteShader(self.fragment);
}

pub fn use(self: Shaders) void {
    gl.UseProgram(self.program);
}
