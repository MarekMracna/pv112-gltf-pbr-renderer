const std = @import("std");
const gl = @import("gl");
const Texture = @import("Texture.zig");

/// Abstracts over an OpenGL framebuffer
const Framebuffer = @This();

pub const Attachment = struct {
    attachment_point: AttachmentPoint,
    texture: *Texture,
    mipmap: u32,
    layer: ?u32 = null,

    pub const AttachmentPoint = enum(gl.@"enum") {
        color0 = gl.COLOR_ATTACHMENT0,
        // TODO: support more
    };
};

var bound_handle: gl.uint = 0;

handle: gl.uint,
width: u32 = 0,
height: u32 = 0,
resized: bool = true,

pub fn screen() Framebuffer {
    return .{
        .handle = 0,
    };
}

pub fn init() Framebuffer {
    var fbos: [1]gl.uint = undefined;
    gl.CreateFramebuffers(1, &fbos);
    return .{
        .handle = fbos[0],
    };
}

pub fn resize(self: *Framebuffer, width: u32, height: u32) void {
    self.width = width;
    self.height = height;
    self.resized = true;
}

pub fn setViewport(self: Framebuffer) void {
    gl.Viewport(0, 0, @intCast(self.width), @intCast(self.height));
}

pub fn aspectRatio(self: Framebuffer) f32 {
    return @as(f32, @floatFromInt(self.width)) / @as(f32, @floatFromInt(self.height));
}

pub fn use(self: Framebuffer) void {
    if (bound_handle != self.handle) {
        gl.BindFramebuffer(gl.FRAMEBUFFER, self.handle);
    }
}

pub fn attach(self: Framebuffer, allocator: std.mem.Allocator, attachments: []const Attachment) !void {
    const locations = try allocator.alloc(gl.@"enum", attachments.len);
    defer allocator.free(locations);

    for (attachments, locations) |attachment, *location| {
        const buffer = attachment.texture.getBuffer();
        location.* = @intFromEnum(attachment.attachment_point);
        if (attachment.layer) |layer| {
            gl.NamedFramebufferTextureLayer(
                self.handle,
                @intFromEnum(attachment.attachment_point),
                buffer.handle,
                @intCast(attachment.mipmap),
                @intCast(layer),
            );
        } else {
            gl.NamedFramebufferTexture(
                self.handle,
                @intFromEnum(attachment.attachment_point),
                buffer.handle,
                @intCast(attachment.mipmap),
            );
        }
    }
    gl.NamedFramebufferDrawBuffers(self.handle, @intCast(locations.len), locations.ptr);
}

pub fn deinit(self: Framebuffer) void {
    if (self.handle != 0) {
        var handles = [1]gl.uint{self.handle};
        gl.DeleteFramebuffers(1, &handles);
    }
}
