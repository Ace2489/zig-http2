const std = @import("std");
const in_debug = true;
const linux = std.os.linux;

pub fn printf0(comptime fmt: []const u8) void {
    std.debug.print(fmt, .{});
}

pub fn printf(comptime fmt: []const u8, arg: anytype) void {
    std.debug.print(fmt, .{arg});
}

pub fn printf2(comptime fmt: []const u8, arg1: anytype, arg2: anytype) void {
    std.debug.print(fmt, .{ arg1, arg2 });
}

pub fn panic(comptime fmt: []const u8, arg: anytype) void {
    if (in_debug) {}
    _ = fmt;
    _ = arg;
}

pub fn socket() !void {
    const raw_fd = linux.socket(linux.AF.INET, linux.SOCK.STREAM, linux.IPPROTO.TCP);

    try checkLinuxError(raw_fd);
    const fd: i32 = @intCast(raw_fd);
}
