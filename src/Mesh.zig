const std = @import("std");
const gl = @import("gl");
const mts = @import("mikk-tspace");
const geo = @import("geometry.zig");
const util = @import("util.zig");
const Vec2 = geo.Vec2(f32);
const Vec3 = geo.Vec3(f32);
const Vec4 = geo.Vec4(f32);
const Cache = @import("cache.zig").Cache;

pub const VertexAttribute = struct {
    pub const Type = enum {
        f32,
        u16,
        // NOTE: We don't support other types
    };

    components: u8,
    type: Type,
    bytes: []const u8,

    pub fn glType(self: VertexAttribute) gl.@"enum" {
        return switch (self.type) {
            .f32 => gl.FLOAT,
            .u16 => gl.UNSIGNED_SHORT,
        };
    }

    pub fn byteSize(self: VertexAttribute) usize {
        const component_size: usize = switch (self.type) {
            .f32 => @sizeOf(f32),
            .u16 => @sizeOf(u16),
        };
        return self.components * component_size;
    }
};

pub const Indices = struct {
    pub const Type = enum {
        u16,
        u32,
    };

    type: Type = .u16,
    bytes: []align(@alignOf(u32)) const u8 = &.{},

    pub fn glType(self: Indices) gl.@"enum" {
        return switch (self.type) {
            .u16 => gl.UNSIGNED_SHORT,
            .u32 => gl.UNSIGNED_INT,
        };
    }

    pub fn byteSize(self: Indices) usize {
        return switch (self.type) {
            .u16 => @sizeOf(u16),
            .u32 => @sizeOf(u32),
        };
    }

    pub fn count(self: Indices) usize {
        return self.bytes.len / self.byteSize();
    }

    pub fn get(self: Indices, index: usize) u32 {
        const bytes = self.bytes[index * self.byteSize() ..][0..self.byteSize()];
        return switch (self.type) {
            .u16 => @as(u32, bytes[1]) << 8 | @as(u32, bytes[0]),
            .u32 => @as(u32, bytes[3]) << 24 | @as(u32, bytes[2]) << 16 | @as(u32, bytes[1]) << 8 | @as(u32, bytes[0]),
        };
    }
};

/// Handles to the GPU buffers of a mesh
pub const Buffers = struct {
    vbos: []gl.uint,
    vao: gl.uint,
    ibo: gl.uint,

    pub fn deinit(self: Buffers, allocator: std.mem.Allocator) void {
        var vaos = [1]gl.uint{self.vao};
        gl.DeleteVertexArrays(1, &vaos);
        gl.DeleteBuffers(@intCast(self.vbos.len), self.vbos.ptr);
        allocator.free(self.vbos);
        var ibos = [1]gl.uint{self.ibo};
        gl.DeleteBuffers(1, &ibos);
    }

    pub fn use(self: Buffers) void {
        gl.BindVertexArray(self.vao);
    }
};

/// Triangle mesh
const Mesh = @This();

vertex_attributes: std.StringHashMapUnmanaged(VertexAttribute) = .{},
indices: Indices = .{},
buffers: Cache(struct {
    value: Buffers,
    pub fn recompute(self: *const Mesh, allocator: std.mem.Allocator, shader_layout: []const []const u8) !Buffers {
        return self.upload(allocator, shader_layout);
    }
}) = .{},

pub fn getBuffers(self: *Mesh, allocator: std.mem.Allocator, shader_layout: []const []const u8) !Buffers {
    return self.buffers.get(.{ self, allocator, shader_layout });
}

pub fn format(self: *const Mesh, comptime fmt: []const u8, opts: std.fmt.FormatOptions, writer: anytype) !void {
    _ = fmt;
    _ = opts;
    try util.writeAll(writer, "Mesh {\n");
    util.indent();
    var it = self.vertex_attributes.iterator();
    while (it.next()) |kv| {
        const name = kv.key_ptr.*;
        const attr = kv.value_ptr;
        try util.print(writer, "{s}:\n", .{name});
        try util.printIndented(writer, "{}\n", .{attr});
    }
    try util.print(
        writer,
        "{} indices of type {} ({} bytes)\n",
        .{ self.indices.count(), self.indices.type, self.indices.bytes.len },
    );
    util.dedent();
    try util.writeAll(writer, "}");
}

pub fn deinit(self: *Mesh, allocator: std.mem.Allocator) void {
    if (self.vertex_attributes.count() > 0) {
        var it = self.vertex_attributes.iterator();
        while (it.next()) |kv| {
            const name = kv.key_ptr.*;
            allocator.free(name);
            const attr = kv.value_ptr;
            allocator.free(attr.bytes);
        }
        self.vertex_attributes.deinit(allocator);
    }
    if (self.indices.bytes.len > 0)
        allocator.free(self.indices.bytes);
    if (self.buffers.valid)
        self.buffers.value.deinit(allocator);
}

pub fn hasAttribute(self: *const Mesh, attribute: []const u8) bool {
    return self.vertex_attributes.contains(attribute);
}

pub fn addAttribute(self: *Mesh, allocator: std.mem.Allocator, name: []const u8, components: u8, attr_type: VertexAttribute.Type, bytes: []const u8) !void {
    const buf = try allocator.dupe(u8, bytes);
    errdefer allocator.free(buf);
    const name_owned = try allocator.dupe(u8, name);
    errdefer allocator.free(name_owned);
    try self.vertex_attributes.putNoClobber(allocator, name_owned, .{
        .type = attr_type,
        .components = components,
        .bytes = buf,
    });
}

pub fn addIndices(self: *Mesh, allocator: std.mem.Allocator, indices_type: Indices.Type, bytes: []const u8) !void {
    const buf = try allocator.allocWithOptions(u8, bytes.len, @alignOf(u32), null);
    for (buf, bytes) |*dst, src| {
        dst.* = src;
    }
    self.indices = .{
        .bytes = buf,
        .type = indices_type,
    };
}

/// Uploads the vertex data to the GPU according to shader_layout
/// shader_layout maps the layout location to the vertex attribute name
pub fn upload(self: *const Mesh, allocator: std.mem.Allocator, shader_layout: []const []const u8) !Buffers {
    // Calculate how many buffers to allocate
    var n_vbos: usize = 0;
    for (shader_layout) |name| {
        if (self.vertex_attributes.contains(name))
            n_vbos += 1;
    }

    const vbos = try allocator.alloc(gl.uint, n_vbos);
    errdefer allocator.free(vbos);
    gl.CreateBuffers(@intCast(vbos.len), vbos.ptr);
    errdefer gl.DeleteBuffers(@intCast(vbos.len), vbos.ptr);

    var vaos: [1]gl.uint = undefined;
    gl.CreateVertexArrays(1, &vaos);
    errdefer gl.DeleteVertexArrays(1, &vaos);
    const vao = vaos[0];

    var vbo_index: usize = 0;
    for (shader_layout, 0..) |name, i| {
        const vertex_attribute = self.vertex_attributes.get(name) orelse continue;
        const vbo = vbos[vbo_index];
        const bytes = vertex_attribute.bytes;
        gl.NamedBufferStorage(vbo, @intCast(bytes.len), bytes.ptr, 0);

        // The shaders expect attributes at certain locations even if the mesh doesn't have them
        const binding: gl.uint = @intCast(i);
        const attrib: gl.uint = @intCast(i);

        gl.EnableVertexArrayAttrib(vao, attrib);
        gl.VertexArrayVertexBuffer(vao, binding, vbo, 0, @intCast(vertex_attribute.byteSize()));
        gl.VertexArrayAttribFormat(vao, attrib, vertex_attribute.components, vertex_attribute.glType(), gl.FALSE, 0);
        gl.VertexArrayAttribBinding(vao, attrib, binding);
        vbo_index += 1;
    }

    var ibos: [1]gl.uint = undefined;
    gl.CreateBuffers(1, &ibos);
    const ibo = ibos[0];
    {
        const bytes = self.indices.bytes;
        gl.NamedBufferStorage(ibo, @intCast(bytes.len), bytes.ptr, 0);
    }
    gl.VertexArrayElementBuffer(vao, ibo);

    return .{
        .vbos = vbos,
        .vao = vao,
        .ibo = ibo,
    };
}

pub fn computeTangents(self: *Mesh, allocator: std.mem.Allocator) !void {
    try std.io.getStdOut().writer().print("COMPUTING TANGENTS ({} faces)...\n", .{self.indices.count() / 3});
    const Context = struct {
        const Self = @This();
        mesh: *Mesh,
        tangents: []align(1) [4]f32,
        pub fn getNumFaces(ctx: *Self) u32 {
            return @intCast(ctx.mesh.indices.count() / 3);
        }
        pub fn getNumVerticesOfFace(ctx: *Self, face: u32) u32 {
            _ = ctx;
            _ = face;
            return 3;
        }
        pub fn getPosition(ctx: *Self, face: u32, vert: u32) [3]f32 {
            const va = ctx.mesh.vertex_attributes.get("POSITION").?;
            const index = ctx.mesh.indices.get(3 * face + vert);
            const poss = std.mem.bytesAsSlice([3]f32, va.bytes);
            if (index >= poss.len) {
                var max: u32 = 0;
                for (0..ctx.mesh.indices.count()) |i| {
                    const ix = ctx.mesh.indices.get(i);
                    if (ix > max) {
                        max = ix;
                    }
                }
                std.log.err("max: {}", .{max});
            }
            return poss[index];
        }
        pub fn getNormal(ctx: *Self, face: u32, vert: u32) [3]f32 {
            const va = ctx.mesh.vertex_attributes.get("NORMAL").?;
            const index = ctx.mesh.indices.get(3 * face + vert);
            return std.mem.bytesAsSlice([3]f32, va.bytes)[index];
        }
        pub fn getTexCoord(ctx: *Self, face: u32, vert: u32) [2]f32 {
            const va = ctx.mesh.vertex_attributes.get("TEXCOORD_0").?;
            const index = ctx.mesh.indices.get(3 * face + vert);
            return std.mem.bytesAsSlice([2]f32, va.bytes)[index];
        }
        pub fn setTSpace(ctx: *Self, tang: [3]f32, sign: f32, face: u32, vert: u32) void {
            const index = ctx.mesh.indices.get(3 * face + vert);
            const tang_out = &ctx.tangents[index];
            tang_out[0] = tang[0];
            tang_out[1] = tang[1];
            tang_out[2] = tang[2];
            tang_out[3] = sign;
        }
    };
    const tangents = try allocator.allocWithOptions([4]f32, self.indices.count(), 1, null);
    errdefer allocator.free(tangents);
    var ctx = Context{
        .mesh = self,
        .tangents = tangents,
    };
    if (!mts.genTangSpaceDefault(&ctx)) {
        return error.TangentGenerationFailed;
    }
    const va_name = try allocator.dupe(u8, "TANGENT");
    errdefer allocator.free(va_name);
    try self.vertex_attributes.putNoClobber(allocator, va_name, .{
        .components = 4,
        .type = .f32,
        .bytes = std.mem.sliceAsBytes(tangents),
    });
}
