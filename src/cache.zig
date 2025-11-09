const std = @import("std");

/// Abstraction over a cached value
pub fn Cache(comptime S: type) type {
    const v = std.meta.fieldInfo(S, .value);
    const recompute_info = @typeInfo(@TypeOf(S.recompute)).@"fn";
    const Return = recompute_info.return_type.?;
    const return_info = @typeInfo(Return);

    const Closure = struct {
        fn Common(comptime Self: type) type {
            return struct {
                pub const T = v.type;
                pub inline fn get(self: *Self, args: anytype) Return {
                    if (!self.valid) {
                        switch (return_info) {
                            .error_union => {
                                self.value = try @call(.auto, S.recompute, args);
                                self.valid = true;
                            },
                            .optional => {
                                if (@call(.auto, S.recompute, args)) |new| {
                                    self.value = new;
                                    self.valid = true;
                                } else {
                                    return null;
                                }
                            },
                            else => {
                                self.value = @call(.auto, S.recompute, args);
                                self.valid = true;
                            },
                        }
                    }
                    return self.value;
                }
                pub inline fn invalidate(self: *Self) void {
                    self.valid = false;
                }
            };
        }
    };
    const default_value_ptr_opt: ?*const v.type = @alignCast(@ptrCast(v.default_value));
    if (default_value_ptr_opt) |default_value_ptr| {
        return struct {
            value: v.type = default_value_ptr.*,
            valid: bool = true,
            pub usingnamespace Closure.Common(@This());
        };
    } else {
        return struct {
            value: v.type = undefined,
            valid: bool = false,
            pub usingnamespace Closure.Common(@This());
        };
    }
}
