const std = @import("std");
const Mesh = @import("Mesh.zig");

pub const POSITIONS = [_]f32{ -1.0, 1.0, -1.0, -1.0, -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, 1.0, -1.0, -1.0, 1.0, -1.0, -1.0, -1.0, 1.0, -1.0, -1.0, -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, -1.0, -1.0, 1.0, 1.0, -1.0, -1.0, 1.0, 1.0, -1.0, -1.0, 1.0, -1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, -1.0, 1.0, -1.0, -1.0, -1.0, -1.0, 1.0, -1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, -1.0, 1.0, -1.0, -1.0, 1.0, -1.0, 1.0, -1.0, 1.0, 1.0, -1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, -1.0, 1.0, 1.0, -1.0, 1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, 1.0, 1.0, -1.0, -1.0, 1.0, -1.0, -1.0, -1.0, -1.0, 1.0, 1.0, -1.0, 1.0 };

pub const INDICES = blk: {
    var buf: [36]u16 = undefined;
    for (0..36) |i| {
        buf[i] = i;
    }
    break :blk buf;
};

pub fn initMesh(allocator: std.mem.Allocator) !Mesh {
    var mesh: Mesh = .{};
    errdefer mesh.deinit(allocator);
    const posdata = std.mem.sliceAsBytes(POSITIONS[0..]);
    try mesh.addAttribute(allocator, "POSITION", 3, .f32, posdata);
    const inddata = std.mem.sliceAsBytes(INDICES[0..]);
    try mesh.addIndices(allocator, .u16, inddata);
    return mesh;
}
