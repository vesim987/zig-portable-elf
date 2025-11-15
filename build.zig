const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});

    const lib = b.addLibrary(.{
        .linkage = .static,
        .name = "loader",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = .ReleaseSafe, // for some reasons only ReleaseSafe works
            .root_source_file = b.path("src/loader.zig"),
        }),
    });
    lib.root_module.strip = false;
    lib.root_module.single_threaded = true;
    lib.bundle_compiler_rt = true;
    // b.installArtifact(lib);

    const exe = b.addExecutable(.{
        .name = "example",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = .ReleaseFast,
            .root_source_file = b.path("src/main.zig"),
        }),
    });
    // exe.root_module.addCSourceFile(.{ .file = b.path("src/main.c") });
    exe.linkage = .dynamic;
    exe.linkLibC();
    // exe.root_module.strip = true;
    const portableFile = makePortableInner(b, lib, exe);
    b.getInstallStep().dependOn(&portableFile.step);

    b.installArtifact(exe);
}

fn makePortableInner(b: *std.Build, loader: *std.Build.Step.Compile, exe: *std.Build.Step.Compile) *std.Build.Step.InstallFile {
    exe.linkLibrary(loader);
    exe.entry = .{ .symbol_name = "_real_start" };

    const program_header_remover = b.addExecutable(.{
        .name = "program_header_remover",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/program_header_remover.zig"),
            .optimize = .ReleaseFast,
            .target = b.resolveTargetQuery(.{}),
        }),
    });

    const header_remover = b.addRunArtifact(program_header_remover);
    header_remover.addFileArg(exe.getEmittedBin());
    const exe_without_program_header = header_remover.addOutputFileArg(b.fmt("{s}.no_program_header", .{exe.name}));

    const objcopy = b.addSystemCommand(&.{
        "objcopy", "--remove-section", ".interp",
    });
    objcopy.addFileArg(exe_without_program_header);
    const exe_without_interp_section = objcopy.addOutputFileArg(b.fmt("{s}.no_interp_section", .{exe.name}));

    const patchelf = b.addSystemCommand(&.{
        "patchelf", "--remove-needed", "ld-linux-x86-64.so.2",
    });
    patchelf.addFileArg(exe_without_interp_section);
    patchelf.addArg("--output");
    const final_exe = patchelf.addOutputFileArg(b.fmt("{s}.no_interp_section", .{exe.name}));

    return exe.step.owner.addInstallFileWithDir(final_exe, .bin, b.fmt("{s}.portable", .{exe.name}));
}

pub fn makePortable(dep: *std.Build.Dependency, exe: *std.Build.Step.Compile) !*std.Build.Step.InstallFile {
    const loader = dep.artifact("loader");
    makePortableInner(loader, dep.builder, exe);
}
