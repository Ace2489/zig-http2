const std = @import("std");
const platform = @import("platform.zig");
const IpAddress = platform.IpAddress;
const log = std.log;
const max = std.math.maxInt;


pub fn listen(connection: *Http2Session, ip_address: IpAddress, buf: []u8) !u64 {
    const socket = try platform.socket(true);
    errdefer platform.close(socket);

    try platform.bindAndListen(socket, ip_address);

    var ip_buf: [32]u8 = undefined;
    const ip_string = try formatIpAddress(&ip_buf, ip_address);

    log.info("Listening on {s}", .{ip_string});

    while (true) {
        const current_request_socket = try platform.accept(socket);
        var recv_buf: [256]u8 = undefined;
        log.info("Established connection with ip: {s}\n", .{try formatIpAddress(&ip_buf, current_request_socket.address)});
        const message = try platform.readFromSocket(current_request_socket.handle, &recv_buf);
        log.info("Received message from ip: {s}:\n{s}\n", .{ try formatIpAddress(&ip_buf, message.source), message.data_read });
        @memcpy(buf[0..message.length], message.data_read);
        return message.length;
        // try http2Session(message.data_read);
    }
    _ = connection;
}

pub fn formatIpAddress(buf: []u8, ip: IpAddress) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buf);
    try ip.format(&writer);
    return writer.buffer[0..writer.end];
}

pub fn listen_raw_ip(connection: *Http2Session, host: []const u8, port: u16) !void {
    const parsedIp = try IpAddress.parse(host, port);
    return listen(connection, parsedIp);
}

pub fn http2Session(buf: []u8) !void {
    if (buf.len < preface_len) return error.ShortPreface;
    if (!std.mem.eql(u8, buf[0..preface_len], client_preface[0..])) return error.InvalidPreface;

    var header: FrameHeader = undefined;
    try parseHttp2Header(buf[preface_len..], &header);
    printf("Parsed header: {}\n", header);

    const consumed = preface_len + frame_header_len;
    const payload_bytes = buf[consumed..];
    try validateSettingsPayload(payload_bytes, header.len);
    processSettingsPayload(payload_bytes);
}


pub fn validateSettingsPayload(bytes: []u8, payload_len: u24) !void {
}

pub fn printSettingsPayload(bytes: []u8) void {
    expect(bytes.len % 6 == 0, "Bytes: {any}. ", .{bytes});
    var idx: u64 = 0;
    while (idx < bytes.len) : (idx += 6) {
        printf2("Raw ident:{x}. Raw value: {x}\n", bytes[idx .. idx + 2], bytes[idx + 2 .. idx + 6]);
    }
}

// const header_bytes: *align(1) const u72 = @ptrCast(bytes[0..frame_header_len]);
// const big_endian_header = header_bytes.*;
// const little_endian_header = @byteSwap(big_endian_header);

// header.* = @bitCast(little_endian_header);

//There's a hidden case where a SETTINGS frame with a length in the header of x
//Sends *more* than the speciifed length of bytes for the payload
//As far as I can tell, the spec doesn't say anything about this.
//Usually, I'd opt to just discard the rest, but we're in development, and I want to see all mismatches.
//So we fail on that case, for now.

    if (bytes.len != payload_len) return error.PayloadNotSpecifiedLength;
if (bytes.len % 6 != 0) return error.FrameSizeError;

const FrameType = enum(u8) {
    data = 0x00,
    headers = 0x01,
    priority = 0x02,
    rst_stream = 0x03,
    settings = 0x04,
    _,
};

const FrameHeader = packed struct(u72) {
    stream_identifier: u31,
    reserved: u1,
    flags: u8,
    type: FrameType,
    len: u24,

    pub const settings: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .settings, .len = 0 };
};

const Flags = struct {
    const SettingsAck: u8 = 0x1;
};
