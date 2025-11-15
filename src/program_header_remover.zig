const std = @import("std");

pub fn main() !void {
    const input = std.mem.span(std.os.argv[1]);
    const output = std.mem.span(std.os.argv[2]);

    const input_file = try std.fs.openFileAbsolute(input, .{ .mode = .read_only });
    defer input_file.close();

    const output_file = try std.fs.createFileAbsolute(output, .{});
    defer output_file.close();

    const data = try input_file.readToEndAlloc(std.heap.page_allocator, std.math.maxInt(usize));
    defer std.heap.page_allocator.free(data);

    // TODO: use elf parser for this
    const index = std.mem.indexOf(u8, data, "\x03\x00\x00\x00\x04\x00\x00\x00") orelse return error.NotFound;
    data[index] = 0;

    try output_file.writeAll(data);
}
