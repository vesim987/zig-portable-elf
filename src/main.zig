const std = @import("std");

pub fn main() !void {
    _ = std.c.printf("Hello World! %s\n", std.os.argv[0]);
}
