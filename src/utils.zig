const std = @import("std");

pub fn printf0(comptime fmt: []const u8) void {
    std.debug.print(fmt, .{});
}

pub fn printf(comptime fmt: []const u8, arg: anytype) void {
    std.debug.print(fmt, .{arg});
}

pub fn printf2(comptime fmt: []const u8, arg1: anytype, arg2: anytype) void {
    std.debug.print(fmt, .{ arg1, arg2 });
}
