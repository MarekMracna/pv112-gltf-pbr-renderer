const std = @import("std");
const gl = @import("gl");
const geo = @import("geometry.zig");
const util = @import("util.zig");
const Vec3 = geo.Vec3(f32);
const Mat4x4 = geo.Mat4x4(f32);
const Camera = @import("Camera.zig");
const Material = @import("Material.zig");
const Mesh = @import("Mesh.zig");
const Node = @import("Node.zig");
const Texture = @import("Texture.zig");
const Transform = @import("Transform.zig");

/// Visible 3D model
const Model = @This();

pub const Primitive = struct {
    mesh: Mesh,
    material: *Material,
    pub fn deinit(self: *@This(), allocator: std.mem.Allocator) void {
        self.mesh.deinit(allocator);
    }
};

node: *Node,
primitives: []Primitive,

pub fn deinit(self: *Model, allocator: std.mem.Allocator) void {
    for (self.primitives) |*primitive|
        primitive.deinit(allocator);
    if (self.primitives.len > 0)
        allocator.free(self.primitives);
}

pub fn draw(self: *Model, allocator: std.mem.Allocator, camera: *Camera, lights: [3]usize) !void {
    var transform = self.node.worldTransform();

    const model_matrix = transform.modelMatrix();
    const mvp = camera.viewProj().mul(model_matrix);
    const normal_matrix = transform.normalMatrix();

    for (self.primitives) |*primitive| {
        const vao = try primitive.mesh.getBuffers(allocator, &.{ "POSITION", "TEXCOORD_0", "NORMAL", "TANGENT", "COLOR_0" });
        vao.use();
        const shaders = try primitive.material.getShaders(allocator, &primitive.mesh, lights);
        shaders.use();
        try primitive.material.use(allocator);
        gl.ProgramUniformMatrix4fv(shaders.program, 0, 1, gl.FALSE, @ptrCast(&mvp.cols));
        gl.ProgramUniformMatrix4fv(shaders.program, 1, 1, gl.FALSE, @ptrCast(&model_matrix.cols));
        gl.ProgramUniformMatrix4fv(shaders.program, 2, 1, gl.FALSE, @ptrCast(&normal_matrix.cols));
        gl.ProgramUniform3fv(shaders.program, 3, 1, &camera.transform.position.mem);
        const indices = primitive.mesh.indices;
        gl.DrawElements(gl.TRIANGLES, @intCast(indices.count()), indices.glType(), 0);
    }
}
