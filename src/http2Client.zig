const std = @import("std");
const platform = @import("platform.zig");
const printf = platform.printf;
const printf2 = platform.printf2;
const linux = std.os.linux;
const errno = linux.errno;
const net = std.Io.net;
const parseIp4Address = net.Ip4Address.parse;

pub const errors = error{
    UnsupportedFrameType,
    PayloadSmallerThanSpecifiedLength,
} || Http2Errors || LinuxErrors || net.Ip4Address.ParseError;

pub const Http2Errors = error{
    ProtocolError,
    InvalidHeader,
    FrameSizeError,
};

//TODO: It seems like unnecessary wrapping to return custom errors over the easily recognisable Linux errors
//Is there a way to comptime-magically create errors sets from the Linux error enum?
//UPDATE: NADA. Even the std uses this pattern.
//Alright, then
pub const LinuxErrors = error{
    ///EPERM - Not permitted
    NotPermitted,
    NoSuchFileOrDirectory,
    NoSuchProcess,
    InterruptedSyscall,
    IoError,
    NoSuchDeviceOrAddress,
    ConnectionRefused,
    HostUnreachable,
    UnknownError,
};

//Http2 Constants
//Source: I made it up.
///https://www.rfc-editor.org/rfc/rfc9113.html#name-http-2-connection-preface
pub const http2_connection_preface = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";

///https://www.rfc-editor.org/rfc/rfc9113.html#name-frame-format
pub const frame_header_len = 9;

///This only exists to test my HTTP/2 server. I am *not* writing an HTTP/2 client -- well, we'll see.
pub const Client = struct {
    pub const empty: Client = .{ .socket_fd = @bitCast(@as(isize, -1)) };
    socket_fd: usize,

    //There are roughly three cases when connecting to a server:
    // - TLS connections -- in this case, we negotiate with the server and send a connection preface(I'm not sure about this)
    // - Non-TLS connection to a server which we know supports HTTP/2 -- this allows us to send the preface and immediately start sending frames.
    // - Non-TLS connecton to a server whose HTTP/2 support is unknown. I don't quite know how to handle this.

    // This function describes the second case, for ease of testing HTTP/2 fundamentals without bring TLS and ALPN into this.
    // I'll have to tackle the other ones later.

    ///Connect to an HTTP/2 server with "prior knowledge" over a cleartext TCP connection
    ///Only supports Ipv4, for now
    pub fn connect(client: *Client, host: []const u8, port: u16) errors!void {
        const raw_fd = linux.socket(linux.AF.INET, linux.SOCK.STREAM, linux.IPPROTO.TCP);

        try checkLinuxError(raw_fd);
        const fd: i32 = @intCast(raw_fd);

        const address = try parseIp4Address(host, port);

        const socket_addr: linux.sockaddr.in = .{ .port = std.mem.nativeToBig(u16, address.port), .addr = @bitCast(address.bytes) };
        const socket_addr_len = @sizeOf(@TypeOf(socket_addr));

        const ret = linux.connect(fd, &socket_addr, socket_addr_len);
        try checkLinuxError(ret);

        try sendClientConnectionPreface(fd, FrameHeader.Settings);

        //TODO: Why 1024? This could easily be larger or smaller:
        //From the spec, the size could go up to 16384 for a frame without an explicitly set size,
        //and 4 billion for a frame which has an explicitly set size.
        //There must be a nicer way of handling this socket-reading subsystem

        var recv_buf: [1024]u8 = undefined;
        const frame_len = try readFromSocket(recv_buf[0..], fd);
        const frame_bytes = recv_buf[0..frame_len];
        const frame_header = try parseHttp2Header(frame_bytes);

        printf("Settings header: {}\n", frame_header);
        if (frame_header.type != FrameType.settings) return errors.UnsupportedFrameType;

        try validateSettingsPayload(frame_bytes[frame_header_len..], frame_header.len);

        //TODO: Implement proper payload parsing
        var idx: usize = frame_header_len;
        while (idx < frame_len) : (idx += 6) {
            printf2("Raw ident:{x}. Raw value: {x}\n", frame_bytes[idx .. idx + 2], frame_bytes[idx + 2 .. idx + 6]);
        }

        printf("Raw frame bytes: {any}\n", frame_bytes);

        try ackServerSettingsFrame(fd);
        // var settings_header = FrameHeader.Settings;
        // _ = &settings_header;
        // // settings_header.flags = Flags.;
        // const le_bytes: u72 = @bitCast(settings_header);
        // const bytes = std.mem.toBytes(@byteSwap(le_bytes));

        // var count: usize = 0;
        // printf("settings: {any}\n", bytes[0..frame_header_len]);
        // while (count != frame_header_len) {
        //     count += linux.write(fd, bytes[0..], frame_header_len);
        //     try checkLinuxError(count);
        // }
        {
            const f_len = try readFromSocket(recv_buf[0..], fd);
            const f_bytes = recv_buf[0..f_len];
            const f_header = try parseHttp2Header(f_bytes);
            printf("HEader: {}\n", f_header);
        }
        client.socket_fd = raw_fd;
    }
};

pub fn readFromSocket(buf: []u8, socket_fd: i32) !usize {
    const read = linux.read(socket_fd, buf[0..].ptr, buf.len);
    try checkLinuxError(read);
    return read;
}

pub fn checkLinuxError(val: usize) errors!void {
    const err = errno(val);
    if (err == .SUCCESS) return;
    return switch (err) {
        .PERM => error.NotPermitted,
        .NOENT => error.NoSuchFileOrDirectory,
        .SRCH => error.NoSuchProcess,
        .INTR => error.InterruptedSyscall,
        .IO => error.IoError,
        .NXIO => error.NoSuchDeviceOrAddress,
        .CONNREFUSED => error.ConnectionRefused,
        .HOSTUNREACH => error.HostUnreachable,
        else => {
            std.debug.panic("{}\n", .{err});
            error.UnknownError;
        },
    };
}

pub fn sendClientConnectionPreface(socket_fd: i32, settings_header: FrameHeader) errors!void {
    const header_be = std.mem.nativeToBig(u72, @bitCast(settings_header));
    var bytes = std.mem.toBytes(header_be);
    // _ = bytes;

    var count: usize = 0;
    while (count != http2_connection_preface.len) {
        count += linux.write(socket_fd, http2_connection_preface.ptr, http2_connection_preface.len);
        try checkLinuxError(count);
    }

    count = 0;
    while (count != bytes.len) {
        count += linux.write(socket_fd, &bytes, bytes.len);
        try checkLinuxError(count);
    }
}
pub fn parseHttp2Header(bytes: []const u8) errors!FrameHeader {
    //TODO: There's probably a more spec-compliant error for this
    if (bytes.len < frame_header_len) return errors.InvalidHeader;

    const header_bytes: *align(1) const u72 = @ptrCast(bytes[0..frame_header_len]);
    const big_endian_header = header_bytes.*;
    const little_endian_header = @byteSwap(big_endian_header);

    return @bitCast(little_endian_header);
}

pub fn ackServerSettingsFrame(socket_fd: i32) !void {
    var settings_header = FrameHeader.Settings;
    settings_header.flags = Flags.SettingsAck;
    const le_bytes: u72 = @bitCast(settings_header);
    const bytes = std.mem.toBytes(@byteSwap(le_bytes));

    var count: usize = 0;
    printf("settings ack: {any}\n", bytes[0..frame_header_len]);
    while (count != frame_header_len) {
        count += linux.write(socket_fd, bytes[0..], frame_header_len);
        try checkLinuxError(count);
    }
}

pub fn validateSettingsPayload(bytes: []u8, payload_len: u24) errors!void {
    //There's a hidden case where a SETTINGS frame with a length in the header of x
    //Sends *more* than the speciifed length of bytes for the payload
    //As far as I can tell, the spec doesn't say anything about this.
    //Usually, I'd opt to just discard the rest, but we're in development, and I want to see all mismatches.
    //So we fail on that case, for now.

    printf2("Bytes: {}. payload: {}\n", bytes.len, payload_len);
    if (bytes.len != payload_len) return errors.PayloadSmallerThanSpecifiedLength;
    if (bytes.len % 6 != 0) return error.FrameSizeError;
}

const FrameType = enum(u8) {
    data = 0x00,
    headers = 0x01,
    priority = 0x02,
    rst_stream = 0x03,
    settings = 0x04,
    _,

    const max_tag: usize = blk: {
        const fields = @typeInfo(FrameType).@"enum";
        var maxEnum = 0;
        for (fields.fields) |field| {
            if (field.value > maxEnum) maxEnum = field.value;
        }
        break :blk maxEnum;
    };
};

const FrameHeader = packed struct(u72) {
    stream_identifier: u31,
    reserved: u1,
    flags: u8,
    type: FrameType,
    len: u24,

    pub const Settings: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .settings, .len = 0 };
};

const Flags = struct {
    const SettingsAck: u8 = 0x1;
};
