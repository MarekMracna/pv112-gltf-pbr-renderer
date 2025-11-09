const std = @import("std");
const gl = @import("gl");
const Animation = @import("Animation.zig");
const Cache = @import("cache.zig").Cache;
const Camera = @import("Camera.zig");
const Light = @import("Light.zig");
const Node = @import("Node.zig");
const Resources = @import("Resources.zig");

const Scene = @This();

resources: *Resources,
root_nodes: []*Node,

lights_ubo: Cache(struct {
    value: void,
    pub fn recompute(scene: *const Scene, allocator: std.mem.Allocator, count: [3]usize, handle: gl.uint) !void {
        const n_dir, const n_pt, const n_spot = count;
        const size = n_dir * Light.Directional.SIZE + n_pt * Light.Point.SIZE + n_spot * Light.Spot.SIZE;
        const buf = try allocator.alloc(u8, size);
        defer allocator.free(buf);
        var cursor: usize = 0;
        {
            var it = scene.resources.iter(.lights);
            while (it.next()) |light| {
                if (light.type == .directional) {
                    const l = Light.Directional.fromLight(light);
                    for (std.mem.asBytes(&l)) |b| {
                        buf[cursor] = b;
                        cursor += 1;
                    }
                }
            }
        }
        {
            var it = scene.resources.iter(.lights);
            while (it.next()) |light| {
                if (light.type == .point) {
                    const l = Light.Point.fromLight(light);
                    for (std.mem.asBytes(&l)) |b| {
                        buf[cursor] = b;
                        cursor += 1;
                    }
                }
            }
        }
        {
            var it = scene.resources.iter(.lights);
            while (it.next()) |light| {
                if (light.type == .spot) {
                    const l = Light.Spot.fromLight(light);
                    for (std.mem.asBytes(&l)) |b| {
                        buf[cursor] = b;
                        cursor += 1;
                    }
                }
            }
        }
        gl.NamedBufferSubData(handle, 0, @intCast(size), buf.ptr);
    }
}) = .{},

lights_buffer: Cache(struct {
    value: gl.uint,
    pub fn recompute(count: [3]usize) gl.uint {
        const n_dir, const n_pt, const n_spot = count;
        const size = n_dir * Light.Directional.SIZE + n_pt * Light.Point.SIZE + n_spot * Light.Spot.SIZE;
        var bufs: [1]gl.uint = undefined;
        gl.CreateBuffers(1, &bufs);
        gl.NamedBufferStorage(bufs[0], @intCast(size), null, gl.DYNAMIC_STORAGE_BIT);
        return bufs[0];
    }
}) = .{},

pub fn draw(self: *Scene, allocator: std.mem.Allocator, camera: *Camera) !void {
    const count = self.countLights();
    const buffer = self.lights_buffer.get(.{count});
    try self.lights_ubo.get(.{ self, allocator, count, buffer });
    gl.BindBufferBase(gl.UNIFORM_BUFFER, 0, buffer);

    var it = self.resources.iter(.models);
    while (it.next()) |model| {
        try model.draw(allocator, camera, count);
    }
}

pub fn countLights(self: *const Scene) [3]usize {
    var n_dir: usize = 0;
    var n_pt: usize = 0;
    var n_spot: usize = 0;
    var it = self.resources.iter(.lights);
    while (it.next()) |light| {
        switch (light.type) {
            .directional => n_dir += 1,
            .point => n_pt += 1,
            .spot => n_spot += 1,
        }
    }
    return .{ n_dir, n_pt, n_spot };
}

pub fn animate(self: *Scene, time: f32) void {
    var it = self.resources.iter(.animations);
    while (it.next()) |animation| {
        animation.update(time);
    }
    self.lights_ubo.invalidate();
}

pub fn deinit(self: *Scene, allocator: std.mem.Allocator) void {
    allocator.free(self.root_nodes);
    self.resources.deinit(allocator);
    if (self.lights_buffer.valid) {
        var bufs: [1]gl.uint = .{self.lights_buffer.value};
        gl.DeleteBuffers(1, &bufs);
        self.lights_buffer.invalidate();
    }
}

pub fn embed(self: *Scene, into: *Scene, node: *Node) !void {
    if (self.lights_buffer.valid) {
        var bufs: [1]gl.uint = .{self.lights_buffer.value};
        gl.DeleteBuffers(1, &bufs);
        self.lights_buffer.invalidate();
    }

    into.resources.append(self.resources);

    node.* = .{ .children = self.root_nodes };
    for (node.children) |child|
        child.parent = node;
}
