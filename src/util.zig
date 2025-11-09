pub var print_indent: usize = 0;

pub fn indent() void {
    print_indent += 1;
}

pub fn dedent() void {
    print_indent -= 1;
}

pub fn print(writer: anytype, comptime fmt: []const u8, args: anytype) !void {
    for (0..print_indent) |_| {
        try writer.writeAll("  ");
    }
    try writer.print(fmt, args);
}

pub fn printIndented(writer: anytype, comptime fmt: []const u8, args: anytype) !void {
    indent();
    try writer.print(fmt, args);
    dedent();
}

pub fn writeAll(writer: anytype, str: []const u8) !void {
    for (0..print_indent) |_| {
        try writer.writeAll("  ");
    }
    try writer.writeAll(str);
}
