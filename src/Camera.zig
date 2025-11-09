const std = @import("std");
const geo = @import("geometry.zig");
const Vec3 = geo.Vec3(f32);
const Mat4x4 = geo.Mat4x4(f32);
const Transform = @import("Transform.zig");
const Cache = @import("cache.zig").Cache;
const Framebuffer = @import("Framebuffer.zig");

const Camera = @This();

transform: Transform = .{},
/// FOV in radians
fov: f32 = std.math.degreesToRadians(70),
near_plane: f32 = 0.1,
far_plane: f32 = 100,

framebuffer: Framebuffer,

view_matrix: Cache(struct {
    value: Mat4x4,
    pub fn recompute(camera: *Camera) Mat4x4 {
        return camera.transform.inverseMatrix();
    }
}) = .{},
proj_matrix: Cache(struct {
    value: Mat4x4,
    pub fn recompute(camera: *Camera) Mat4x4 {
        return geo.perspectiveProjectionMatrix(
            camera.fov,
            camera.framebuffer.aspectRatio(),
            camera.near_plane,
            camera.far_plane,
        );
    }
}) = .{},
view_proj: Cache(struct {
    value: Mat4x4,
    pub fn recompute(camera: *Camera) Mat4x4 {
        return camera.projMatrix().mul(camera.viewMatrix());
    }
}) = .{},

pub inline fn viewMatrix(self: *Camera) Mat4x4 {
    return self.view_matrix.get(.{self});
}

pub inline fn projMatrix(self: *Camera) Mat4x4 {
    return self.proj_matrix.get(.{self});
}

pub inline fn viewProj(self: *Camera) Mat4x4 {
    return self.view_proj.get(.{self});
}

pub fn invalidateView(self: *Camera) void {
    self.view_matrix.invalidate();
    self.view_proj.invalidate();
}

pub fn invalidateProj(self: *Camera) void {
    self.proj_matrix.invalidate();
    self.view_proj.invalidate();
}

/// Extracts the camera frame's right vector
pub fn right(camera: *Camera) Vec3 {
    return Vec3.init(camera.viewMatrix().row(0));
}

/// Extracts the camera frame's up vector
pub fn up(camera: *Camera) Vec3 {
    return Vec3.init(camera.viewMatrix().row(1));
}

/// Extracts the camera frame's forward vector
pub fn forward(camera: *Camera) Vec3 {
    return Vec3.init(camera.viewMatrix().row(2));
}
