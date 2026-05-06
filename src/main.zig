const std = @import("std");
const linux = std.os.linux;
const max = std.math.maxInt;
const posix = std.posix;

const utils = @import("utils.zig");
const printf0 = utils.printf0;
const printf = utils.printf;
const printf2 = utils.printf2;

const http2 = @import("http2.zig");

pub fn main() !void {
    var connection: http2.Client = .empty;

    try http2.Client.connect(&connection, "127.0.0.1", 3000);

    // const message_read = recv_buf[0..read];
    // printf("Raw int: {any}\n", @as([9]u8, @bitCast(raw_int)));
    // const frame: FrameHeader = @bitCast(raw_int);
    // printf("Frame: {}\n", frame);
}

pub fn expect(condition: bool, comptime message: []const u8, fmt: anytype) void {
    if (condition) return;
    printf(message, fmt);
    std.process.exit(1);
}
