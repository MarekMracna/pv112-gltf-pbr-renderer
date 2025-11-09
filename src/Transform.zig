const std = @import("std");
const geo = @import("geometry.zig");
const util = @import("util.zig");
const Vec3 = geo.Vec3(f32);
const Vec4 = geo.Vec4(f32);
const Quat = geo.Quat(f32);
const Mat4x4 = geo.Mat4x4(f32);
const Cache = @import("cache.zig").Cache;

const Transform = @This();

position: Vec3 = .init(.{ 0, 0, 0 }),
rotation: Quat = .init(1, 0, 0, 0),
scale: Vec3 = .init(.{ 1, 1, 1 }),

model_matrix: Cache(struct {
    value: Mat4x4,
    pub fn recompute(self: *Transform) Mat4x4 {
        var res = self.rotation.unitToMatrix();
        const scale = self.scale.mem;
        for (res.cols[0..3], scale) |*col, s| {
            for (col[0..3]) |*x| {
                x.* *= s;
            }
        }
        const x, const y, const z = self.position.mem;
        res.cols[3] = .{ x, y, z, 1 };
        return res;
    }
}) = .{},

normal_matrix: Cache(struct {
    value: Mat4x4,
    pub fn recompute(self: *Transform) Mat4x4 {
        return self.inverseMatrix().transpose();
    }
}) = .{},

inverse_matrix: Cache(struct {
    value: Mat4x4,
    pub fn recompute(self: *Transform) Mat4x4 {
        var res = self.rotation.unitToMatrix().transpose();
        const pos = self.position.mem;
        const t = Vec4.init(.{ -pos[0], -pos[1], -pos[2], 1 });
        const d = res.apply(t);
        res.cols[3] = d.mem;
        const scale = self.scale.mem;
        for (&res.cols) |*col| {
            for (col[0..3], scale) |*x, s| {
                x.* /= s;
            }
        }
        return res;
    }
}) = .{},

pub fn modelMatrix(self: *Transform) Mat4x4 {
    return self.model_matrix.get(.{self});
}

pub fn inverseMatrix(self: *Transform) Mat4x4 {
    return self.inverse_matrix.get(.{self});
}

pub fn normalMatrix(self: *Transform) Mat4x4 {
    return self.normal_matrix.get(.{self});
}

pub fn invalidateMatrices(self: *Transform) void {
    self.model_matrix.invalidate();
    self.inverse_matrix.invalidate();
    self.normal_matrix.invalidate();
}

pub fn setPosition(self: *Transform, pos: anytype) void {
    self.position.set(pos);
    self.invalidateMatrices();
}

pub fn moveBy(self: *Transform, delta: Vec3) void {
    self.setPosition(self.position.add(delta));
}

pub fn setRotation(self: *Transform, rot: Quat) void {
    self.rotation = rot;
    self.invalidateMatrices();
}

pub fn rotateBy(self: *Transform, rot: Quat) void {
    self.setRotation(rot.after(self.rotation));
}

pub fn setScale(self: *Transform, scale: anytype) void {
    self.scale = .init(scale);
    self.invalidateMatrices();
}

pub fn scaleBy(self: *Transform, scale: anytype) void {
    self.setScale(self.scale.mul(.init(scale)));
}

pub fn fromMatrix(mat: Mat4x4) Transform {
    const position = Vec3.init(mat.cols[3][0..3]);
    const c0 = Vec4.init(mat.cols[0][0..4].*);
    const c1 = Vec4.init(mat.cols[1][0..4].*);
    const c2 = Vec4.init(mat.cols[2][0..4].*);
    const sx = c0.len();
    const sy = c1.len();
    const sz = c2.len();
    const r0 = c0.normalized();
    const r1 = c1.normalized();
    const r2 = c2.normalized();
    const rotation = Quat.fromMatrix(Mat4x4{ .cols = .{ r0.mem, r1.mem, r2.mem, .{ 0, 0, 0, 1 } } });
    return .{
        .position = position,
        .rotation = rotation,
        .scale = .init(.{ sx, sy, sz }),
    };
}

pub fn parent(self: Transform, parent_transform: Transform) Transform {
    // REVIEW: Rotate the scaling factor?
    // const ps = parent_transform.scale;
    // return .{
    //     .position = parent_transform.position.add(self.position.mul(ps)),
    //     .rotation = parent_transform.rotation.after(self.rotation),
    //     .scale = ps.mul(self.scale),
    // };
    var p = parent_transform;
    var l = self;
    const pm = p.modelMatrix();
    const lm = l.modelMatrix();
    const nm = pm.mul(lm);
    return fromMatrix(nm);
}
