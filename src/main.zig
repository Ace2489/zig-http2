const std = @import("std");
const linux = std.os.linux;
const max = std.math.maxInt;
const posix = std.posix;

const platform = @import("platform.zig");
const printf0 = platform.printf0;
const printf = platform.printf;
const pf2 = platform.printf2;
const IN = linux.POLL.IN;
const HUP = linux.POLL.HUP;
// const Server = @import("server.zig");
pub const client_preface: []const u8 = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";
pub const preface_len = 24;
pub const frame_header_len: u64 = 9;

pub const Setting = packed struct(u48) {
    value: u32,
    identifier: u16,
};
pub fn main(init: std.process.Init) !void {
    @compileLog(@sizeOf(Setting));
    // const v = main;
    const serverfd = try platform.socket(true);
    const ip = try std.Io.net.IpAddress.parse("127.0.0.1", 3000);
    var ip_buf: [32]u8 = undefined;

    const socket_addr: linux.sockaddr.in = .{ .port = std.mem.nativeToBig(u16, ip.ip4.port), .addr = @bitCast(ip.ip4.bytes) };
    const socket_addr_len = @sizeOf(@TypeOf(socket_addr));

    _ = try platform.checkLinuxError(linux.connect(serverfd, &socket_addr, socket_addr_len));
    // try platform.bindAndListen(serverfd, ip);

    var frameheader = FrameHeader.settings;
    try sendClientConnectionPreface(serverfd, &frameheader);
    _ = init;
    _ = &ip_buf;
}

pub fn sendClientConnectionPreface(socket_fd: i32, header: *FrameHeader) !void {
    printf("[SEND] {any}\n", client_preface);
    try platform.write(socket_fd, client_preface);

    var storage: u136 = undefined;
    header.flags = 0x01;
    const settings: []u8 = @constCast(serialiseHeader(header, @ptrCast(&storage)));

    var recv_buf: [64]u8 = @splat(0);

    var read = try platform.recvFrom(socket_fd, recv_buf[0..]);
    printf("RECV: {any}\n", read.data_read);

    // _ = settings;
    try platform.write(socket_fd, settings);

    read = try platform.recvFrom(socket_fd, recv_buf[0..]);
    printf("RECV: {any}\n", read.data_read);
}
pub const FrameHeader = packed struct(u72) {
    stream_identifier: u31,
    reserved: u1,
    flags: u8,
    type: FrameType,
    len: u24,

    pub const settings: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .settings, .len = 0 };
    pub const ping: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .ping, .len = 8 };
};
pub const FrameType = enum(u8) { data = 0x00, headers = 0x01, priority = 0x02, rst_stream = 0x03, settings = 0x04, ping = 0x06, _ };

pub fn serialiseHeader(header: *FrameHeader, storage: *u72) []const u8 {
    storage.* = std.mem.nativeToBig(u72, @bitCast(header.*));
    return std.mem.asBytes(storage);
}
