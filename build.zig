const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});

    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "project",
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });

    const run_cmd = b.addRunArtifact(exe);

    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    const gl_bindings = @import("zigglgen").generateBindingsModule(b, .{
        .api = .gl,
        .version = .@"4.5",
        .profile = .core,
        .extensions = &.{},
    });
    exe.root_module.addImport("gl", gl_bindings);

    const glfw_dep = b.dependency("mach-glfw", .{
        .target = target,
        .optimize = optimize,
    });
    exe.root_module.addImport("mach-glfw", glfw_dep.module("mach-glfw"));

    const zstbi_dependency = b.dependency("zstbi", .{
        .target = target,
        .optimize = optimize,
    });
    exe.root_module.addImport("zstbi", zstbi_dependency.module("root"));
    exe.linkLibrary(zstbi_dependency.artifact("zstbi"));

    const mikk_tspace_dependency = b.dependency("mikk-tspace", .{
        .target = target,
        .optimize = optimize,
    });
    exe.root_module.addImport("mikk-tspace", mikk_tspace_dependency.module("root"));
    exe.linkLibrary(mikk_tspace_dependency.artifact("mikk-tspace"));

    const pretty = b.dependency("pretty", .{
        .target = target,
        .optimize = optimize,
    });
    exe.root_module.addImport("pretty", pretty.module("pretty"));

    b.installArtifact(exe);
}
