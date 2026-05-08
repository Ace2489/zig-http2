const std = @import("std");
const platform = @import("platform.zig");
const IpAddress = platform.IpAddress;
const printf2 = platform.printf2;
const printf = platform.printf;
const log = std.log;

pub const Connection = struct {};

pub fn listen(connection: *Connection, ip_address: IpAddress) !void {
    const socket = try platform.socket(true);
    errdefer platform.close(socket);

    try platform.bindAndListen(socket, ip_address);

    var ip_buf: [32]u8 = undefined;
    const ip_string = try formatIpAddress(&ip_buf, ip_address);

    log.info("Listening on {s}", .{ip_string});

    while (true) {
        const current_request_socket = try platform.accept(socket);
        var recv_buf: [128]u8 = undefined;
        log.info("Established connection with ip: {s}\n", .{try formatIpAddress(&ip_buf, current_request_socket.address)});
        const message = try platform.readFromSocket(current_request_socket.handle, &recv_buf);
        log.info("Received message from ip: {s}: {any}\n", .{ try formatIpAddress(&ip_buf, message.source), message.data_read });
    }
    _ = connection;
}
pub fn listen_raw_ip(connection: *Connection, host: []const u8, port: u16) !void {
    const parsedIp = try IpAddress.parse(host, port);
    return listen(connection, parsedIp);
}

pub fn formatIpAddress(buf: []u8, ip: IpAddress) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buf);
    try ip.format(&writer);
    return writer.buffer[0..writer.end];
}
