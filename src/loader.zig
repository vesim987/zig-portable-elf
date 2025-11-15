const std = @import("std");

const builtin = @import("builtin");
const native_arch = builtin.cpu.arch;
const native_os = builtin.os.tag;

pub fn detectDynamicLoader() callconv(.c) noreturn {
    const allocator = std.heap.page_allocator;

    const argc = rsp_backup[0];
    const argv = @as([*][*:0]u8, @ptrCast(rsp_backup + 1));

    const envp_optional: [*:null]?[*:0]u8 = @ptrCast(@alignCast(argv + argc + 1));
    var envp_count: usize = 0;
    while (envp_optional[envp_count]) |_| : (envp_count += 1) {}
    const envp = @as([*][*:0]u8, @ptrCast(envp_optional))[0..envp_count];

    var libc_start_main: ?*anyopaque = @extern(*anyopaque, .{
        .name = "__libc_start_main",
        .linkage = .weak,
    });
    // workaround for bug in zig compiler
    _ = &libc_start_main;

    if (libc_start_main == null) {
        const info = std.zig.system.resolveTargetQuery(.{}) catch @panic("wat");
        const dynamic_loader = info.dynamic_linker.get() orelse @panic("failed to find dyanmic linker");

        const ldso_null = allocator.dupeZ(u8, dynamic_loader) catch @panic("oom");
        defer allocator.free(ldso_null);

        var new_argv = allocator.allocSentinel(?[*:0]const u8, argc + 1, null) catch @panic("oom");
        defer allocator.free(new_argv);
        new_argv[0] = ldso_null;

        for (new_argv[1..], argv[0..argc]) |*new_arg, arg| {
            new_arg.* = arg;
        }

        const result = std.os.linux.execve(ldso_null, @ptrCast(new_argv), @ptrCast(envp.ptr));
        std.debug.print("execve failed: {}", .{result});
        std.os.linux.exit(@intCast(result));
    }

    asm volatile (switch (native_arch) {
            .x86_64 =>
            \\ movq %[rsp_backup], %%rsp
            \\ movq %[rdx_backup], %%rdx
            \\ jmp _start
            ,
            else => @compileError("unsupported arch"),
        }
        : [rsp_backup] "=m" (rsp_backup),
          [rdx_backup] "=m" (rdx_backup),
    );

    std.os.linux.exit(1);
}

var rsp_backup: [*]usize = undefined;
var rdx_backup: [*]usize = undefined;

pub fn _real_start() callconv(.naked) noreturn {
    asm volatile (switch (native_arch) {
            .x86_64 =>
            \\ xorl %%ebp, %%ebp
            \\ movq %%rsp, %[rsp_backup]
            \\ movq %%rdx, %[rdx_backup]
            \\ andq $-16, %%rsp
            \\ callq %[detectDynamicLoader:P]
            ,
            else => @compileError("unsupported arch"),
        }
        : [rsp_backup] "=m" (rsp_backup),
          [rdx_backup] "=m" (rdx_backup),
        : [detectDynamicLoader] "X" (&detectDynamicLoader),
    );
}

comptime {
    @export(&_real_start, .{ .name = "_real_start", .linkage = .strong });
}
