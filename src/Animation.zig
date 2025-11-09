const std = @import("std");
const geo = @import("geometry.zig");
const Vec3 = geo.Vec3(f32);
const Quat = geo.Quat(f32);
const Node = @import("Node.zig");

/// A keyframe animation abstraction over Nodes
const Animation = @This();

pub const Channel = struct {
    node: *Node,
    times: []const f32,
    values: []const u8,
    property: AnimatedProperty,

    pub fn deinit(self: @This(), allocator: std.mem.Allocator) void {
        allocator.free(std.mem.sliceAsBytes(self.times));
        allocator.free(self.values);
    }
};

channels: []const Channel,
length: f32,

pub fn deinit(self: Animation, allocator: std.mem.Allocator) void {
    for (self.channels) |channel|
        channel.deinit(allocator);
    if (self.channels.len > 0)
        allocator.free(self.channels);
}

/// Updates the Node's state to the keyframe at time `time`.
pub fn update(self: *const Animation, time: f32) void {
    const offset = @mod(time, self.length);

    for (self.channels) |channel| {
        animateChannel(&channel, offset);
    }
}

pub fn animateChannel(self: *const Channel, offset: f32) void {
    // TODO: Use binary search, times are sorted
    var next: usize = 0;
    for (self.times) |t| {
        if (t >= offset) break;
        next += 1;
    }

    const prev = next -| 1;
    next = @min(next, self.times.len - 1);

    const progress = if (next != prev)
        (offset - self.times[prev]) / (self.times[next] - self.times[prev])
    else
        0;

    switch (self.property) {
        .translation => {
            const k1 = cast(Vec3, self.values)[prev];
            const k2 = cast(Vec3, self.values)[next];
            self.node.local_transform.position = .lerp(k1, k2, progress);
        },
        .rotation => {
            const x1, const y1, const z1, const w1 = cast([4]f32, self.values)[prev];
            const x2, const y2, const z2, const w2 = cast([4]f32, self.values)[next];
            const k1 = Quat.init(w1, x1, y1, z1);
            const k2 = Quat.init(w2, x2, y2, z2);
            self.node.local_transform.rotation = .slerp(k1, k2, progress);
        },
    }
    self.node.invalidateTransform();
}

fn cast(comptime T: type, bytes: []const u8) [*]const T {
    return @alignCast(@ptrCast(bytes.ptr));
}

pub const AnimatedProperty = enum {
    translation,
    rotation,
    // TODO: Support more properties
};
