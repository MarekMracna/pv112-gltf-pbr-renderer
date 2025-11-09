const std = @import("std");
const Mesh = @import("Mesh.zig");

pub const POSITIONS = [_]f32{
    -1.0, 1.0,  0.0,
    -1.0, -1.0, 0.0,
    1.0,  1.0,  0.0,
    1.0,  -1.0, 0.0,
};

pub const TEXCOORDS = [_]f32{
    0, 1,
    0, 0,
    1, 1,
    1, 0,
};

pub const INDICES = [_]u16{ 0, 1, 2, 2, 1, 3 };

pub fn initMesh(allocator: std.mem.Allocator) !Mesh {
    var mesh: Mesh = .{};
    errdefer mesh.deinit(allocator);
    const posdata = std.mem.sliceAsBytes(POSITIONS[0..]);
    try mesh.addAttribute(allocator, "POSITION", 3, .f32, posdata);
    const texdata = std.mem.sliceAsBytes(TEXCOORDS[0..]);
    try mesh.addAttribute(allocator, "TEXCOORD_0", 2, .f32, texdata);
    const inddata = std.mem.sliceAsBytes(INDICES[0..]);
    try mesh.addIndices(allocator, .u16, inddata);
    return mesh;
}
