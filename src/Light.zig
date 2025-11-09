const std = @import("std");
const geo = @import("geometry.zig");
const Color = geo.Vec3(f32);
const Node = @import("Node.zig");
const Transform = @import("Transform.zig");

const Light = @This();

color: Color = .init(.{ 1, 1, 1 }),
intensity: f32 = 1,
type: Type,
node: *Node,

pub fn deinit(self: *Light, allocator: std.mem.Allocator) void {
    _ = self;
    _ = allocator;
}

pub const Type = union(enum) {
    directional,
    spot: struct {
        inner_cone_angle: f32 = 0,
        outer_cone_angle: f32 = std.math.pi / 4.0,
    },
    point,
};

pub const Directional = extern struct {
    color: [3]f32 align(16),
    intensity: f32,
    direction: [3]f32,
    pub const SIZE = std.mem.alignForward(usize, @sizeOf(@This()), @alignOf(@This()));
    pub fn fromLight(light: *const Light) @This() {
        return .{
            .color = light.color.mem,
            .intensity = light.intensity,
            .direction = light.node.worldTransform().rotation.dir().mem,
        };
    }
};

pub const Point = extern struct {
    color: [3]f32 align(16),
    intensity: f32,
    position: [3]f32,
    pub const SIZE = std.mem.alignForward(usize, @sizeOf(@This()), @alignOf(@This()));
    pub fn fromLight(light: *const Light) @This() {
        return .{
            .color = light.color.mem,
            .intensity = light.intensity,
            .position = light.node.worldTransform().position.mem,
        };
    }
};

pub const Spot = extern struct {
    color: [3]f32 align(16),
    intensity: f32,
    direction: [3]f32,
    inner_cos: f32,
    position: [3]f32,
    outer_cos: f32,
    pub const SIZE = std.mem.alignForward(usize, @sizeOf(@This()), @alignOf(@This()));
    pub fn fromLight(light: *const Light) @This() {
        const wt = light.node.worldTransform();
        const ci = @cos(light.type.spot.inner_cone_angle);
        const co = @cos(light.type.spot.outer_cone_angle);
        // const scale = 1 / @max(0.001, ci - co);
        // const offset = -co * scale;
        return .{
            .color = light.color.mem,
            .intensity = light.intensity,
            .direction = wt.rotation.dir().mem,
            .inner_cos = ci,
            .position = wt.position.mem,
            .outer_cos = co,
        };
    }
};
