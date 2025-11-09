const std = @import("std");
const Animation = @import("Animation.zig");
const Light = @import("Light.zig");
const Mesh = @import("Mesh.zig");
const Node = @import("Node.zig");
const Material = @import("Material.zig");
const Model = @import("Model.zig");
const Primitive = Model.Primitive;
const Texture = @import("Texture.zig");

/// An abstraction over resource memory storage
const Resources = @This();

animations: []Animation = &.{},
lights: []Light = &.{},
materials: []Material = &.{},
models: []Model = &.{},
nodes: []Node = &.{},
textures: []Texture = &.{},
next: ?*Resources = null, // Resources can form a linked list

pub fn deinit(self: *Resources, allocator: std.mem.Allocator) void {
    for (self.animations) |*animation|
        animation.deinit(allocator);
    if (self.animations.len > 0)
        allocator.free(self.animations);
    for (self.lights) |*light|
        light.deinit(allocator);
    if (self.lights.len > 0)
        allocator.free(self.lights);
    for (self.materials) |*material|
        material.deinit(allocator);
    if (self.materials.len > 0)
        allocator.free(self.materials);
    for (self.models) |*model|
        model.deinit(allocator);
    if (self.models.len > 0)
        allocator.free(self.models);
    for (self.nodes) |*node|
        node.deinit(allocator);
    if (self.nodes.len > 0)
        allocator.free(self.nodes);
    for (self.textures) |*texture|
        texture.deinit(allocator);
    if (self.textures.len > 0)
        allocator.free(self.textures);

    if (self.next) |next|
        next.deinit(allocator);

    allocator.destroy(self);
}

pub fn Iter(comptime field: @TypeOf(.enum_literal)) type {
    const fields = std.meta.fields(Resources);
    for (fields) |f| {
        if (std.mem.eql(u8, f.name, @tagName(field))) {
            return struct {
                pub const T = std.meta.Child(f.type);
                resources: *Resources,
                index: usize = 0,
                pub fn next(self: *@This()) ?*T {
                    const res = @field(self.resources, f.name);
                    if (self.index >= res.len) {
                        if (self.resources.next) |n| {
                            self.resources = n;
                            self.index = 0;
                            return self.next();
                        }
                        return null;
                    }
                    const r = &res[self.index];
                    self.index += 1;
                    return r;
                }
            };
        }
    }
    @compileError(std.fmt.comptimePrint("No field named {s} in Resources", .{@tagName(field)}));
}

pub fn iter(self: *Resources, comptime field: @TypeOf(.enum_literal)) Iter(field) {
    const fields = std.meta.fields(Resources);
    inline for (fields) |f| {
        if (std.mem.eql(u8, f.name, @tagName(field))) {
            return .{ .resources = self };
        }
    }
    unreachable;
}

pub fn append(self: *Resources, tail: *Resources) void {
    if (self.next) |next| {
        return next.append(tail);
    }
    self.next = tail;
}
