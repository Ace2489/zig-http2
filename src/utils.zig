const std = @import("std");
const printf = @import("platform.zig").printf;

pub fn ie(e: anytype) @typeInfo(@TypeOf(e)).@"enum".tag_type {
    return @intFromEnum(e);
}

pub fn comptimeDeref(value: anytype) std.meta.Child(@TypeOf(value)) {
    const T = @TypeOf(value);
    const t_info = @typeInfo(T);

    if (t_info != .pointer) @compileError("Cannot deref non-pointer type " ++ T);

    if (t_info.pointer.size != .one) @compileError("Cannot deref pointer to multiple items " ++ T);

    return t_info.pointer.sentinel().?;
}

pub fn expectMsg(condition: bool, comptime message: []const u8, fmt: anytype) void {
    if (condition) return;
    printf(message, fmt);
    std.process.exit(1);
}

pub fn trapIfFalse(condition: bool) void {
    if (!condition) @breakpoint();
}
