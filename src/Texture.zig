const std = @import("std");
const gl = @import("gl");
const zstbi = @import("zstbi");
const util = @import("util.zig");
const Cache = @import("cache.zig").Cache;

const Texture = @This();

const PixelFormat = enum {
    rgb24,
    rgba32,
    rgb16f,
    rg16f,

    pub fn glSized(self: PixelFormat, srgb: bool) gl.@"enum" {
        return switch (self) {
            .rgb24 => if (srgb) gl.SRGB8 else gl.RGB8,
            .rgba32 => if (srgb) gl.SRGB8_ALPHA8 else gl.RGBA8,
            .rgb16f => gl.RGB16F,
            .rg16f => gl.RG16F,
        };
    }

    pub fn glBase(self: PixelFormat) gl.@"enum" {
        return switch (self) {
            .rgb24 => gl.RGB,
            .rgba32 => gl.RGBA,
            .rgb16f => gl.RGB,
            .rg16f => gl.RG,
        };
    }

    pub fn dataType(self: PixelFormat) gl.@"enum" {
        return switch (self) {
            .rgb24, .rgba32 => gl.UNSIGNED_BYTE,
            .rg16f, .rgb16f => gl.HALF_FLOAT,
        };
    }
};

pub const TextureType = enum {
    @"2d",
    cubemap,
};

pub const Buffer = struct {
    handle: gl.uint,
    pub fn deinit(self: Buffer) void {
        var handles = [1]gl.uint{self.handle};
        gl.DeleteTextures(1, &handles);
    }

    pub fn use(self: Buffer, texture_unit: usize) void {
        gl.BindTextureUnit(@intCast(texture_unit), self.handle);
    }

    pub fn genMipmaps(self: Buffer) void {
        gl.GenerateTextureMipmap(self.handle);
    }
};

texture_type: TextureType,
width: u32 = 1,
height: u32 = 1,
mipmaps: u32 = 1,
pixel_format: PixelFormat,
srgb: bool,
bytes: []const []const u8,
buffer: Cache(struct {
    value: Buffer,
    pub fn recompute(self: *const Texture, generate_mipmaps: bool) Buffer {
        return self.upload(generate_mipmaps);
    }
}) = .{},

pub fn getBuffer(self: *Texture) Buffer {
    return self.buffer.get(.{ self, true });
}

pub fn getBufferWithoutMipmapGen(self: *Texture) Buffer {
    return self.buffer.get(.{ self, false });
}

/// Initializes a Texture from one or more zigimg.ImageUnmanaged
/// Consumes and deinits the image
pub fn fromImages(allocator: std.mem.Allocator, images: []const *zstbi.Image, texture_type: TextureType, srgb: bool) !Texture {
    var deinited: usize = 0;
    errdefer for (images[deinited..]) |image| {
        image.deinit();
    };

    if (images.len > 1 and texture_type == .@"2d")
        return error.InvalidTextureType;
    if (texture_type == .cubemap and images.len != 6)
        return error.InvalidTextureType;

    const width = images[0].width;
    const height = images[0].height;
    const num_components = images[0].num_components;
    // TODO: Check bytes_per_component

    if (texture_type == .cubemap and width != height)
        return error.InvalidCubemapSize;

    const bytes = try allocator.alloc([]const u8, images.len);
    errdefer allocator.free(bytes);

    const hdr = images.len == 1 and images[0].is_hdr;

    for (images, 0..) |image, i| {
        if (image.width != width or image.height != height)
            return error.InconsistentDimensions;
        if (image.num_components != num_components)
            return error.InconsistentPixelFormat;
        bytes[i] = try allocator.dupe(u8, image.data);
        image.deinit();
        deinited += 1;
    }

    const mipmaps: u32 = if (hdr) 1 else switch (texture_type) {
        .@"2d" => std.math.log2(width) + 1,
        .cubemap => 1,
    };

    const pixel_format: PixelFormat = if (hdr) .rgb16f else switch (num_components) {
        3 => .rgb24,
        4 => .rgba32,
        else => return error.UnsupportedImageFormat,
    };

    return .{
        .texture_type = texture_type,
        .width = @intCast(width),
        .height = @intCast(height),
        .mipmaps = @intCast(mipmaps),
        .pixel_format = pixel_format,
        .srgb = srgb,
        .bytes = bytes,
    };
}

pub fn deinit(self: *Texture, allocator: std.mem.Allocator) void {
    for (self.bytes) |bs| {
        allocator.free(bs);
    }
    if (self.bytes.len > 0) {
        allocator.free(self.bytes);
        self.bytes = &.{};
    }
    if (self.buffer.valid) {
        self.buffer.value.deinit();
        self.buffer.invalidate();
    }
}

pub fn format(self: Texture, comptime fmt: []const u8, opts: std.fmt.FormatOptions, writer: anytype) !void {
    _ = fmt;
    _ = opts;
    try util.print(writer, "{s} Texture {{\n", .{@tagName(self.texture_type)});
    util.indent();
    try util.print(writer, "dimensions: {}x{}x{}\n", .{ self.bytes.len, self.width, self.height });
    try util.print(writer, "mipmap levels: {}\n", .{self.mipmaps});
    try util.print(writer, "pixel format: {s}\n", .{@tagName(self.pixel_format)});
    var sum: usize = 0;
    for (self.bytes) |bs| {
        sum += bs.len;
    }
    try util.print(writer, "size: {} bytes\n", .{sum});
    util.dedent();
    try util.writeAll(writer, "}}");
}

pub fn upload(self: *const Texture, generate_mipmaps: bool) Buffer {
    var handles: [1]gl.uint = undefined;
    const target: gl.uint = switch (self.texture_type) {
        .@"2d" => gl.TEXTURE_2D,
        .cubemap => gl.TEXTURE_CUBE_MAP,
    };
    gl.CreateTextures(target, 1, &handles);
    const handle = handles[0];

    switch (self.texture_type) {
        .@"2d" => {
            gl.TextureStorage2D(
                handle,
                @intCast(self.mipmaps),
                self.pixel_format.glSized(self.srgb),
                @intCast(self.width),
                @intCast(self.height),
            );
            if (self.bytes.len > 0) {
                gl.TextureSubImage2D(
                    handle,
                    0,
                    0,
                    0,
                    @intCast(self.width),
                    @intCast(self.height),
                    self.pixel_format.glBase(),
                    self.pixel_format.dataType(),
                    self.bytes[0].ptr,
                );
            }
            if (generate_mipmaps and self.mipmaps > 1) {
                gl.GenerateTextureMipmap(handle);
            }
        },
        .cubemap => {
            gl.TextureStorage2D(
                handle,
                @intCast(self.mipmaps),
                self.pixel_format.glSized(self.srgb),
                @intCast(self.width),
                @intCast(self.height),
            );
            for (self.bytes, 0..) |bs, face| {
                gl.TextureSubImage3D(
                    handle,
                    0,
                    0,
                    0,
                    @intCast(face),
                    @intCast(self.width),
                    @intCast(self.height),
                    1,
                    self.pixel_format.glBase(),
                    self.pixel_format.dataType(),
                    bs.ptr,
                );
            }
            if (generate_mipmaps and self.mipmaps > 1) {
                gl.GenerateTextureMipmap(handle);
            }
        },
    }

    return .{ .handle = handle };
}
