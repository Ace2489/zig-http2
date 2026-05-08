const std = @import("std");
const linux = std.os.linux;
const max = std.math.maxInt;
const posix = std.posix;

const platform = @import("platform.zig");
const printf0 = platform.printf0;
const printf = platform.printf;
const printf2 = platform.printf2;

const Server = @import("server.zig");

pub fn main(init: std.process.Init) !void {
    var connection = Server.Connection{};

    try Server.listen_raw_ip(&connection, "127.0.0.1", 3000);
    _ = init;
}
