const std = @import("std");
const Cache = @import("cache.zig").Cache;
const Transform = @import("Transform.zig");

const Node = @This();

parent: ?*Node = null,
children: []*Node = &.{},

local_transform: Transform = .{},
world_transform: Cache(struct {
    value: Transform,
    pub fn recompute(self: *Node) Transform {
        if (self.parent) |parent_node| {
            return self.local_transform.parent(parent_node.worldTransform());
        }
        return self.local_transform;
    }
}) = .{},

pub fn worldTransform(self: *Node) Transform {
    return self.world_transform.get(.{self});
}

pub fn deinit(self: *Node, allocator: std.mem.Allocator) void {
    if (self.children.len > 0)
        allocator.free(self.children);
}

pub fn invalidateTransform(self: *Node) void {
    self.local_transform.invalidateMatrices();
    self.world_transform.invalidate();
    for (self.children) |child|
        child.invalidateTransform();
}

pub fn setPosition(self: *Node, pos: anytype) void {
    self.local_transform.setPosition(pos);
    self.invalidateTransform();
}

pub fn setRotation(self: *Node, rot: anytype) void {
    self.local_transform.setRotation(rot);
    self.invalidateTransform();
}

pub fn setScale(self: *Node, rot: anytype) void {
    self.local_transform.setScale(rot);
    self.invalidateTransform();
}
