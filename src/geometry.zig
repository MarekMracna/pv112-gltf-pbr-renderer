const std = @import("std");
const util = @import("util.zig");

pub fn Vec2(comptime T: type) type {
    return Vec(2, T, extern struct {
        x: T align(2 * @sizeOf(T)),
        y: T,
    });
}

pub fn Vec3(comptime T: type) type {
    return Vec(3, T, extern struct {
        x: T align(4 * @sizeOf(T)),
        y: T,
        z: T,
    });
}

pub fn Vec4(comptime T: type) type {
    return Vec(4, T, extern struct {
        x: T align(4 * @sizeOf(T)),
        y: T,
        z: T,
        w: T,
    });
}

/// Creates a mask for @shuffle from an enum literal like .xxwyz
pub fn vectorShuffleMask(comptime components: @TypeOf(.enum_literal)) @Vector(@tagName(components).len, i32) {
    comptime {
        const cs = @tagName(components);
        if (cs.len > 4) @compileError("vectorShuffleMask supports vectors only up to length 4");
        const labels = "xyzw"[0..cs.len];
        var m: @Vector(cs.len, i32) = undefined;
        for (cs, 0..) |c, i| {
            m[i] = std.mem.indexOfScalar(u8, labels, c) orelse {
                @compileError(std.fmt.comptimePrint("unknown vector component '{}'", .{c}));
            };
        }
        return m;
    }
}

/// Creates a packed struct for a vector swizzle specified by an enum literal like .xzwy
pub fn vectorStructFromComponents(comptime T: type, comptime components: @TypeOf(.enum_literal)) type {
    const cs = @tagName(components);
    var fields: [cs.len]std.builtin.Type.StructField = undefined;
    for (&fields, cs) |*field, c| {
        field.* = .{
            .name = &[1]u8{c},
            .type = T,
            .default_value = null,
            .is_comptime = false,
            .alignment = 0,
        };
    }
    return @Type(.{ .Struct = std.builtin.Type.Struct{
        .layout = .Packed,
        .backing_integer = null,
        .fields = &fields,
        .decls = &.{},
        .is_tuple = false,
    } });
}

pub fn Vec(comptime N: u8, comptime T: type, comptime Std140Repr: type) type {
    if (N > 4) {
        @compileError("Vec supports only up to 4 dimensions");
    }
    if (std.meta.fieldNames(Std140Repr).len != N) {
        @compileError(std.fmt.comptimePrint("Std140Repr needs to have N ({}) fields", .{N}));
    }
    return struct {
        const Self = @This();
        pub const Std140 = Std140Repr;
        pub const DIMENSION = N;
        mem: [N]T,

        /// Creates a new Vector
        /// The following arguments are allowed:
        /// 0.0; .{0,0,0,0}; .{.x=0, .y=0, .z=0, .w=0}; [_]f32{0,0,0,0}; &[4]f32{0,0,0,0}; @Vector(4, f32){0,0,0,0}
        pub fn init(value: anytype) Self {
            var self: Self = undefined;
            self.set(value);
            return self;
        }

        pub fn vec(self: Self) @Vector(N, T) {
            return self.mem;
        }

        pub fn format(self: Self, comptime fmt: []const u8, options: std.fmt.FormatOptions, writer: anytype) !void {
            try util.print(writer, "Vec{}({}){{", .{ N, T });
            var sep: []const u8 = "";
            var opts = options;
            opts.alignment = .right;
            opts.precision = opts.precision orelse 4;
            opts.width = 8;
            for (self.mem) |coord| {
                try writer.writeAll(sep);
                sep = ", ";
                try std.fmt.formatType(
                    coord,
                    if (comptime std.mem.eql(u8, fmt, "")) "d" else fmt,
                    opts,
                    writer,
                    1,
                );
            }
            try writer.writeAll("}}");
        }

        /// Sets the vector's components
        /// The following arguments are allowed:
        /// 0.0; .{0,0,0,0}; .{.x=0, .y=0, .z=0, .w=0}; [_]f32{0,0,0,0}; &[4]f32{0,0,0,0}; @Vector(4, f32){0,0,0,0}
        pub fn set(self: *Self, value: anytype) void {
            const Value = @TypeOf(value);
            const ti = @typeInfo(Value);
            self.mem = switch (ti) {
                .vector => value,
                .@"struct" => |strct| blk: {
                    if (@hasDecl(Value, "DIMENSION")) {
                        if (Value.DIMENSION < N) {
                            @compileError(std.fmt.comptimePrint("{} cannot be initialized from {} values", .{ Self, Value.DIMENSION }));
                        }
                        break :blk value.mem[0..N].*;
                    }
                    const fields = strct.fields;
                    if (fields.len < N) {
                        @compileError(std.fmt.comptimePrint("{} cannot be initialized from {} values", .{ Self, fields.len }));
                    }
                    var res: [N]T = undefined;
                    if (strct.is_tuple) {
                        inline for (0..N) |i| {
                            res[i] = @field(value, fields[i].name);
                        }
                    } else {
                        const components = "xyzw"[0..N];
                        inline for (components, 0..) |c, i| {
                            const field_name = inline for (fields) |field| {
                                if (comptime std.mem.eql(u8, field.name, &[1]u8{c})) {
                                    break field.name;
                                }
                            } else {
                                @compileError(std.fmt.comptimePrint("missing component '{}' for {} initialization", .{ c, Self }));
                            };
                            res[i] = @field(value, field_name);
                        }
                    }
                    break :blk res;
                },
                .array => blk: {
                    if (value.len < N) {
                        @compileError(std.fmt.comptimePrint("{} cannot be initialized from {} values", .{ Self, value.len }));
                    }
                    break :blk value[0..N].*;
                },
                .pointer => value.*,
                .int, .comptime_int, .float, .comptime_float => @splat(@as(T, value)),
                else => @compileError(std.fmt.comptimePrint("{} cannot be initialized from type '{}'", .{ Self, @TypeOf(value) })),
            };
        }

        /// Get a memory representation specified by std140
        pub fn std140(self: Self) Std140 {
            var res: Std140 = undefined;
            inline for (std.meta.fieldNames(Std140), self.mem) |field, coord| {
                @field(res, field) = coord;
            }
            return res;
        }

        /// Swizzles the components into a new @Vector
        pub fn swizzle(self: Self, comptime components: @TypeOf(.enum_literal)) @Vector(@tagName(components).len, T) {
            const mask = comptime vectorShuffleMask(components);
            return @shuffle(T, self.vec(), undefined, mask);
        }

        /// Swizzles the components into a struct
        pub fn get(self: Self, comptime components: @TypeOf(.enum_literal)) vectorStructFromComponents(T, components) {
            const mask = comptime vectorShuffleMask(components);
            const shuffled = @shuffle(T, self.vec(), undefined, mask);
            return @bitCast(shuffled);
        }

        /// Multiply by a scalar
        pub fn scale(self: Self, a: T) Self {
            return .{ .mem = self.vec() * @as(@Vector(N, T), @splat(a)) };
        }

        /// Add
        pub fn add(a: Self, b: Self) Self {
            return .{ .mem = a.vec() + b.vec() };
        }

        /// Subtract
        pub fn sub(a: Self, b: Self) Self {
            return .{ .mem = a.vec() - b.vec() };
        }

        /// Component-wise product
        pub fn mul(a: Self, b: Self) Self {
            return .{ .mem = a.vec() * b.vec() };
        }

        /// Dot with another vector
        pub fn dot(a: Self, b: Self) T {
            const prod = a.vec() * b.vec();
            return @reduce(.Add, prod);
        }

        /// Cross with another vector
        pub fn cross(a: Vec3(T), b: Vec3(T)) Vec3(T) {
            const xa, const ya, const za = a.mem;
            const xb, const yb, const zb = b.mem;
            return .{ .mem = .{ za * yb - zb * ya, xa * zb - xb * za, ya * xb - yb * xa } };
        }

        /// Euclidean length squared
        pub fn lenSq(self: Self) T {
            return dot(self, self);
        }

        /// Euclidean length
        pub fn len(self: Self) T {
            return std.math.sqrt(self.lenSq());
        }

        /// Scaled to length of 1
        pub fn normalized(self: Self) Self {
            return self.scale(1 / self.len());
        }

        /// Linearly interpolate between v1 and v2
        pub fn lerp(a: Self, b: Self, t: T) Self {
            return a.scale(1 - t).add(b.scale(t));
        }
    };
}

pub fn Quat(comptime T: type) type {
    return struct {
        const Self = @This();
        mem: [4]T, // align(4 * @sizeOf(T)),
        pub fn init(w: T, x: T, y: T, z: T) Self {
            return .{ .mem = .{ w, x, y, z } };
        }
        pub fn format(self: Self, comptime fmt: []const u8, opts: std.fmt.FormatOptions, writer: anytype) !void {
            _ = opts;
            _ = fmt;
            try util.print(
                writer,
                "{d:.4} + {d:.4}i + {d:.4}j + {d:.4}k",
                .{ self.mem[0], self.mem[1], self.mem[2], self.mem[3] },
            );
        }

        pub fn eulerAngles(yaw: f32, pitch: f32, roll: f32) Self {
            const cp = @cos(pitch / 2.0);
            const sp = @sin(pitch / 2.0);
            const cy = @cos(yaw / 2.0);
            const sy = @sin(yaw / 2.0);
            const cr = @cos(roll / 2.0);
            const sr = @sin(roll / 2.0);
            return init(
                cp * cy * cr + sp * sy * sr,
                sp * cy * cr - cp * sy * sr,
                cp * sy * cr + sp * cy * sr,
                cp * cy * sr - sp * sy * cr,
            );
        }
        pub fn conj(self: Self) Self {
            const w, const x, const y, const z = self.mem;
            return init(w, -x, -y, -z);
        }
        pub fn unitToMatrix(self: Self) Mat4x4(T) {
            const w, const x, const y, const z = self.mem;
            return Mat4x4(T).init(.{
                .{ 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w), 0 },
                .{ 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w), 0 },
                .{ 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y), 0 },
                .{ 0, 0, 0, 1 },
            });
        }
        pub fn fromMatrix(mat: Mat4x4(T)) Self {
            const t = mat.cols[0][0] + mat.cols[1][1] + mat.cols[2][2];
            if (t > 0) {
                const r = @sqrt(1 + t);
                const s = 0.5 / r;
                const W = 0.5 * r;
                const X = (mat.cols[2][1] - mat.cols[1][2]) * s;
                const Y = (mat.cols[0][2] - mat.cols[2][0]) * s;
                const Z = (mat.cols[1][0] - mat.cols[0][1]) * s;
                const res = init(W, X, Y, Z);
                return res;
            } else {
                const i: usize = blk: {
                    const m00 = mat.cols[0][0];
                    const m11 = mat.cols[1][1];
                    const m22 = mat.cols[2][2];
                    if (m00 > m11 and m00 > m22)
                        break :blk 0;
                    if (m11 > m22)
                        break :blk 1;
                    break :blk 2;
                };
                const x = i % 3;
                const y = (i + 1) % 3;
                const z = (i + 2) % 3;
                const r = @sqrt(1 + mat.cols[x][x] - mat.cols[y][y] - mat.cols[z][z]);
                const s = 0.5 / r;
                const W = (mat.cols[z][y] - mat.cols[y][z]) * s;
                const v1 = 0.5 * r;
                const v2 = (mat.cols[x][y] + mat.cols[y][x]) * s;
                const v3 = (mat.cols[z][x] + mat.cols[x][z]) * s;
                return switch (i) {
                    0 => init(W, v1, v2, v3),
                    1 => init(W, v3, v1, v2),
                    2 => init(W, v2, v3, v1),
                    else => unreachable,
                };
            }
        }
        pub inline fn after(self: Self, prev: Self) Self {
            return self.mul(prev);
        }
        pub fn mul(q1: Self, q2: Self) Self {
            const w1, const x1, const y1, const z1 = q1.mem;
            const w2, const x2, const y2, const z2 = q2.mem;
            const res = init(
                w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2,
                w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
                w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2,
                w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2,
            );
            return res;
        }
        pub fn norm(self: Self) T {
            const v4 = Vec4(T).init(self.mem);
            return v4.len();
        }
        pub fn unit(self: Self) Self {
            var q: @Vector(4, T) = self.mem;
            q /= @splat(self.norm());
            return init(q[0], q[1], q[2], q[3]);
        }
        pub fn inv(self: Self) Self {
            return self.conj().unit();
        }
        pub fn slerp(q0: Self, q1: Self, t: T) Self {
            var v0 = Vec4(T).init(q0.mem);
            var v1 = Vec4(T).init(q1.mem);
            var dot = v0.dot(v1);

            if (dot < 0) {
                v1 = v1.scale(-1);
                dot = -dot;
            }

            if (dot > 0.9995) {
                const v = v0.lerp(v1, t);
                const w, const x, const y, const z = v.mem;
                return unit(init(w, x, y, z));
            }

            const angle = std.math.acos(dot);
            const sa = @sin(angle);
            const st = @sin(angle * t);
            const ct = @cos(angle * t);

            const k0 = ct - dot * st / sa;
            const k1 = st / sa;

            const v = v0.scale(k0).add(v1.scale(k1));
            const w, const x, const y, const z = v.mem;

            return init(w, x, y, z);
        }
        pub fn apply(self: Self, vec: Vec3(T)) Vec3(T) {
            const q = init(0, vec.mem[0], vec.mem[1], vec.mem[2]);
            const r = self.mul(q).mul(self.conj());
            return .init(r.mem[1..4]);
        }
        pub fn dir(self: Self) Vec3(T) {
            // const res: Vec3(T) = .init(self.mem[1..]);
            // return res.normalized();
            return self.apply(.init(.{ 0, 0, 1 }));
        }
    };
}

/// Column major 4x4 matrix
pub fn Mat4x4(comptime T: type) type {
    return struct {
        const Self = @This();
        cols: [4][4]T align(4 * @sizeOf(T)),
        pub fn init(rows: [4][4]T) Self {
            return .{ .cols = .{
                .{ rows[0][0], rows[1][0], rows[2][0], rows[3][0] },
                .{ rows[0][1], rows[1][1], rows[2][1], rows[3][1] },
                .{ rows[0][2], rows[1][2], rows[2][2], rows[3][2] },
                .{ rows[0][3], rows[1][3], rows[2][3], rows[3][3] },
            } };
        }
        pub fn format(self: @This(), comptime fmt: []const u8, options: std.fmt.FormatOptions, writer: anytype) !void {
            _ = fmt;
            var opts = options;
            opts.alignment = .right;
            opts.precision = opts.precision orelse 4;
            opts.width = 8;
            for (0..4) |i| {
                if (i != 0) {
                    try writer.print("\n", .{});
                }
                try util.writeAll(writer, "| ");
                for (0..4) |j| {
                    try std.fmt.formatType(
                        self.cols[j][i],
                        "d",
                        opts,
                        writer,
                        1,
                    );
                    try writer.print(" ", .{});
                }
                try writer.print("|", .{});
            }
        }
        pub fn apply(m: Self, v: Vec4(T)) Vec4(T) {
            const vx = v.swizzle(.xxxx);
            const mx: @Vector(4, T) = m.cols[0];
            const vy = v.swizzle(.yyyy);
            const my: @Vector(4, T) = m.cols[1];
            const vz = v.swizzle(.zzzz);
            const mz: @Vector(4, T) = m.cols[2];
            const vw = v.swizzle(.wwww);
            const mw: @Vector(4, T) = m.cols[3];
            return .{ .mem = mx * vx + my * vy + mz * vz + mw * vw };
        }
        pub fn mul(a: Self, b: Self) Self {
            const V = Vec4(T);
            const v0 = apply(a, V.init(b.cols[0]));
            const v1 = apply(a, V.init(b.cols[1]));
            const v2 = apply(a, V.init(b.cols[2]));
            const v3 = apply(a, V.init(b.cols[3]));
            return .{ .cols = .{ v0.mem, v1.mem, v2.mem, v3.mem } };
        }
        pub fn diag(a: T) Self {
            return init(.{
                .{ a, 0, 0, 0 },
                .{ 0, a, 0, 0 },
                .{ 0, 0, a, 0 },
                .{ 0, 0, 0, a },
            });
        }
        pub fn identity() Self {
            return diag(1);
        }
        pub fn row(self: Self, index: u2) [4]T {
            return .{
                self.cols[0][index],
                self.cols[1][index],
                self.cols[2][index],
                self.cols[3][index],
            };
        }
        pub fn transpose(self: Self) Self {
            return .{ .cols = .{
                self.row(0),
                self.row(1),
                self.row(2),
                self.row(3),
            } };
        }
        pub fn translate(delta: Vec3(T)) Self {
            const dx, const dy, const dz = delta.mem;
            return init(.{
                .{ 1, 0, 0, dx },
                .{ 0, 1, 0, dy },
                .{ 0, 0, 1, dz },
                .{ 0, 0, 0, 1 },
            });
        }
        pub fn rotateX(angle: f32) Self {
            const c = @cos(angle);
            const s = @sin(angle);
            return init(.{
                .{ 1, 0, 0, 0 },
                .{ 0, c, s, 0 },
                .{ 0, -s, c, 0 },
                .{ 0, 0, 0, 1 },
            });
        }
        pub fn rotateY(angle: f32) Self {
            const c = @cos(angle);
            const s = @sin(angle);
            return init(.{
                .{ c, 0, -s, 0 },
                .{ 0, 1, 0, 0 },
                .{ s, 0, c, 0 },
                .{ 0, 0, 0, 1 },
            });
        }
        pub fn rotateZ(angle: f32) Self {
            const c = @cos(angle);
            const s = @sin(angle);
            return init(.{
                .{ c, s, 0 },
                .{ -s, c, 0 },
                .{ 0, 0, 1, 0 },
                .{ 0, 0, 0, 1 },
            });
        }
    };
}

/// View matrix from eye position, pitch and yaw
/// Expects pitch in radians between -pi/2 and pi/2,
/// yaw in radians between 0 and 2pi.
pub fn fpsViewMatrix(eye: Vec3(f32), pitch: f32, yaw: f32) Mat4x4(f32) {
    const cp = @cos(pitch);
    const sp = @sin(pitch);
    const cy = @cos(yaw);
    const sy = @sin(yaw);

    const x = Vec3(f32).init(.{ cy, 0, -sy });
    const y = Vec3(f32).init(.{ sy * sp, cp, cy * sp });
    const z = Vec3(f32).init(.{ sy * cp, -sp, cp * cy });
    return Mat4x4(f32).init(.{
        .{ x.mem[0], x.mem[1], x.mem[2], -x.dot(eye) },
        .{ y.mem[0], y.mem[1], y.mem[2], -y.dot(eye) },
        .{ z.mem[0], z.mem[1], z.mem[2], -z.dot(eye) },
        .{ 0, 0, 0, 1 },
    });
}

/// Perspective projection matrix
/// Expects FOV in radians, aspect ratio = width/height
pub fn perspectiveProjectionMatrix(fov: f32, aspect_ratio: f32, near_plane: f32, far_plane: f32) Mat4x4(f32) {
    const focal_length = 1 / @tan(fov / 2);
    const x = focal_length / aspect_ratio;
    const y = focal_length;
    const n = near_plane;
    const f = far_plane;
    const f_n = n - f;
    const A = (f + n) / f_n;
    const B = 2 * f * n / f_n;
    return Mat4x4(f32).init(.{
        .{ x, 0, 0, 0 },
        .{ 0, y, 0, 0 },
        .{ 0, 0, A, B },
        .{ 0, 0, -1, 0 },
    });
}
