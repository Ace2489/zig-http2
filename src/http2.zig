const std = @import("std");
const printf = @import("utils.zig").printf;
const printf2 = @import("utils.zig").printf2;
const linux = std.os.linux;
const errno = linux.errno;
const net = std.Io.net;
const parseIp4Address = net.Ip4Address.parse;

pub const errors = error{
    UnsupportedFrameType,
} || Http2Errors || LinuxErrors || net.Ip4Address.ParseError;

pub const Http2Errors = error{ Protocol, InvalidHeader };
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

        var count: usize = 0;
        while (count != http2_connection_preface.len) {
            count += linux.write(fd, http2_connection_preface.ptr, http2_connection_preface.len);
            try checkLinuxError(count);
        }

        //TODO: Why 1024? This could easily be larger or smaller:
        //From the spec, the size could go up to 16384 for a frame without an explicitly set size,
        //and 4 billion for a frame which has an explicitly set size.
        //There must be a nicer way of handling this socket-reading subsystem

        var recv_buf: [1024]u8 = undefined;
        const frame_len = try readFromSocket(recv_buf[0..], fd);
        const frame_bytes = recv_buf[0..frame_len];

        const frame_header = try parseHttp2Header(frame_bytes);

        if (frame_header.type != @intFromEnum(Frame.settings)) return errors.UnsupportedFrameType;
        printf("Settings header: {}\n", frame_header);

        if (true) return;
        const settingsPayload = try parseSettingsPayload(frame_bytes[frame_header.len..]);

        printf("Settings payload: {}\n", settingsPayload);
        client.socket_fd = fd;

        //TODO: Acknowledge the payload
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
        else => error.UnknownError,
    };
}

pub fn parseHttp2Header(bytes: []const u8) errors!FrameHeader {
    //TODO: There's probably a more spec-compliant error for this
    if (bytes.len < frame_header_len) return errors.InvalidHeader;

    const header_bytes: *align(1) const u72 = @ptrCast(bytes[0..frame_header_len]);
    const big_endian_header: u72 = @bitCast(header_bytes.*);
    const little_endian_header = @byteSwap(big_endian_header);

    //See the documentation of FrameHeader below to understand how this works
    return @bitCast(little_endian_header);
}

pub fn parseSettingsPayload(bytes: []const u8) errors!Payload.Settings {
    _ = bytes;
    unreachable;
}

const Frame = enum(u8) {
    data = 0,
    headers = 1,
    priority = 2,
    rst_stream = 3,
    settings = 4,
    _,

    const max_tag: usize = blk: {
        const fields = @typeInfo(Frame).@"enum";
        var maxEnum = 0;
        for (fields.fields) |field| {
            if (field.value > maxEnum) maxEnum = field.value;
        }
        break :blk maxEnum;
    };
};

const Payload = struct {
    const Settings = struct {};
};

//TODO: This explanation could be clearer.. in my defense, though, I'm not sure I fully understand it, myself.
//
//(Paste this into a markdown renderer for a better experience)
/// 1. A packed struct works at the "logical level". From my understanding, though, I'd say it works on
///  big-endian numbers by default. e.g. bitcasting 0x1235 to a `Pack{a:u4, b:u4, d: u16}` would result in:
///    ```zig
///     const expectEqual = @import("std").testing.expectEqual;
///     const Pack = packed struct(u24) {
///         a: u4,
///         b: u4,
///         d: u16,
///     };
///     test "test Packed Cast" {
///         const p: Pack = @bitCast(@as(u24, 0x1235));
///         try expectEqual(p.d, 0x12);
///         try expectEqual(p.b, 3);
///         try expectEqual(p.a, 5);
///     }
///    ```
//
/// 2. Bytes come off the network in BE order. e.g {00, 00, 24| 04| 00| 00, 00, 00, 01}.(I placed bars between the logical fields)
///
/// 3. With regular structs, to properly match this, we'd have to go through each field and flip the values to match our LE encoding (shown below).
///    (We'd need to have this in memory for everything to match up {24, 00, 00| 04| 00| 01, 00, 00, 00})
///
/// 4. Packed structs, on the other hand, allow us to do something interesting:
///    - Treat the entire byte stream as an integer(u72) and flip this int to LE => {01, 00, 00, 00| 00| 04| 24, 00, 00}(I kept the bars to help)
///    - Packed structs read from their last to first field. By flipping the order of the fields in our struct, we can transmute these bytes easily:
///    ```zig
///    packed struct FrameHeader(u72){
///      stream_identifer: u31 => [01, 00, 00, 00]
///      reserved: u1 => [00](bit field in stream identifier)
///      flags: u8 => [00]
///      type: u8 => [04]
///      Length: u24 => [24, 00, 00]
///    }// Everything lines up with what's needed for our LE machine
///    ```
const FrameHeader = packed struct(u72) {
    stream_identifier: u31,
    reserved: u1,
    flags: u8,
    type: u8,
    len: u24,
};
