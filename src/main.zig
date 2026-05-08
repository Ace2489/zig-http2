const std = @import("std");
const linux = std.os.linux;
const max = std.math.maxInt;
const posix = std.posix;

const platform = @import("platform");
const printf0 = platform.printf0;
const printf = platform.printf;
const printf2 = platform.printf2;

pub fn main() !void {
    // var connection: http2.Client = .empty;

    try platform.server();
    // try http2.Client.connect(&connection, "127.0.0.1", 3000);

    // var server: http2Server = .empty;
    // try serverInit(&server, "127.0.0.1", 3000);

    // try server.listen();
}

pub fn expect(condition: bool, comptime message: []const u8, fmt: anytype) void {
    if (condition) return;
    printf(message, fmt);
    std.process.exit(1);
}
