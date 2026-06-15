const std = @import("std");
const utils = @import("utils.zig");
const platform = @import("platform.zig");
const MagicRing = @import("MagicRing.zig");

const assert = std.debug.assert;
const expect = std.testing.expect;

const pf = platform.printf;
const pf2 = platform.printf2;
const chk = platform.checkLinuxError;

const ie = utils.ie;
const expectMsg = utils.expectMsg;
const trapIfFalse = utils.trapIfFalse;
const comptimeDeref = utils.comptimeDeref;

// Constants specified in the RFC:
pub const frame_header_octets: u64 = 9;
pub const client_preface_msg: []const u8 = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"; // Hex: 0x505249202a20485454502f322e300d0a0d0a534d0d0a0d0a

///Min bytes needed from the client for the server to perform the HTTP/2 handshake
pub const server_handshake_bytes: u64 = client_preface_msg.len;

/// An abstraction which to allow errors and successes share code paths
///
/// This has nothing to do with HTTP/2.
pub const Message = struct {
    pub const connection_error: u64 = std.math.maxInt(u32);
    pub const insufficient_bytes: Message = .{ .consumed = 0, .written = 0 };
    pub const emmpty: Message = .{ .consumed = 0, .written = 0 };

    consumed: u64,
    written: u64,

    pub fn is_connection_error(block: *const Message) bool {
        return block.consumed == connection_error;
    }
    pub fn is_insufficient_bytes_error(block: *const Message) bool {
        return block.consumed == insufficient_bytes.consumed;
    }
};

pub const Connection = struct {
    sync: Sync,
    role: Role,
    state: union(enum) { closed, expecting: FrameHeader.Type, running, closing },

    ///The last stream seen by the peer
    ///
    ///Useful to know what to send when sending a GOAWAY frame
    last_received_stream: u31,

    pub const closed = std.mem.zeroInit(Connection, .{ .state = .closed });

    pub const Sync = struct {
        local: [settings_count]Setting,
        pending: [settings_count]Setting, //Need to be acked before they can be applied locally
        remote: [settings_count]Setting,

        ///The valid identifiers fall in the range 1 to 6.
        ///Keep one more slot to make indexing and stuff easier
        pub const settings_count: u64 = 7;
        pub const settings_idx_start: u64 = 1;
        pub const sentinel_idx: u64 = 0;
        pub const pending_val = 0x01;

        pub const defaults: [7]u32 = .{
            0xDEADBEEF, // sentinel
            0x1000, // header_table_size
            0x1, // enable_push
            0x400, // max_concurrent_streams
            0xFFFF, // initial_window_size
            0x4000, // max_frame_size
            0xDEADBEEF, // max_header_list_size
        };

        pub fn hasPending(sync: *Sync) bool {
            return sync.pending[sentinel_idx].value == pending_val;
        }
        pub fn setPending(sync: *Sync, write_buf: []u8, settings: []Setting) !u64 {
            // TODO: This is correct.
            // But it's looking more and more likely that I'll have to integrate timers into this suite.
            if (hasPending(sync) == true) return error.SettingsAlreadyPending;

            var header = FrameHeader.settings;
            const payload_size = (settings_count - settings_idx_start) * Setting.size;
            header.length = payload_size;

            const written = serialiseHeader(write_buf, &header);
            // @memcpy(out_buf[0..FrameHeader.size], serialiseHeader(&header, &storage)[0..FrameHeader.size]);

            var payload_start = written;
            for (settings[settings_idx_start..]) |s| {
                var raw = std.mem.nativeToBig(u48, @bitCast(s));
                @memcpy(write_buf[payload_start .. payload_start + Setting.size], std.mem.asBytes(&raw)[0..Setting.size]);
                payload_start += Setting.size;
            }

            sync.pending[sentinel_idx].value = pending_val;
            //payload_start is now the count of bytes written
            return payload_start;
        }

        pub fn acknowledgePending(sync: *Sync) Message {
            if (!hasPending(sync)) @panic("Received a SETTINGS ack without a pending frame");
            @memcpy(&sync.local, &sync.pending);
            return Message.emmpty;
        }
    };

    pub const Role = enum { server, client };

    ///Error codes and messages as defined in the RFC
    pub const RfcError = enum(u8) {
        no_error = 0x00,
        protocol_error,
        internal_error,
        flow_control_error,
        settings_timeout,
        stream_closed,
        frame_size_error,
        refused_stream,
        cancel,
        compression_error,
        connect_error,
        enhance_your_calm,
        inadequate_security,
        http_1_1_required,
    };
    comptime {
        //Make sure that the values line up with the spec
        for (@typeInfo(RfcError).@"enum".fields, 0..14) |field, i| assert(field.value == i);
    }

    ///This function **will not** validate the given settings.
    ///
    ///If you're not sure, leave the field null to use the recommended defaults.
    ///
    ///If you're familiar with the spec and/or are hacking around, go ahead!!
    pub fn handshake(conn: *Connection, self_role: Role, read_buf: []const u8, write_buf: []u8, settings: ?*const [7]u32) Message {
        //TODO: The initial value for max_header_list_size needs to be set to an actual value from the spec, rather than DEADBEEF
        const defaults = (settings orelse &Sync.defaults).*;

        for (0..Sync.settings_count) |i| {
            conn.sync.local[i] = .{ .identifier = @enumFromInt(i), .value = defaults[i] };
            conn.sync.remote[i] = conn.sync.local[i];
        }

        if (self_role == .server) {
            conn.sync.local[ie(SettingIdentifier.enable_push)] = .{ .identifier = .enable_push, .value = 0 };
            conn.sync.remote[ie(SettingIdentifier.enable_push)] = .{ .identifier = .enable_push, .value = 1 };
            if (!std.mem.eql(u8, client_preface_msg, read_buf[0..client_preface_msg.len])) return conn.connectionError(write_buf, .protocol_error);
        }

        assert(conn.sync.hasPending() == false); //We can't have pending settings right after initialising the connection
        const payload_len = conn.sync.setPending(write_buf, &conn.sync.local) catch unreachable; //See earlier assertion
        conn.state = .{ .expecting = .settings };

        return .{ .consumed = client_preface_msg.len, .written = payload_len };
    }

    pub fn recv(conn: *Connection, read_buf: []const u8, write_buf: []u8) Message {
        var frame_header: FrameHeader = undefined;
        const header_len = parseHeader(read_buf, &frame_header);
        if (header_len == 0) return Message.insufficient_bytes;

        if (conn.state == .expecting) {
            if (frame_header.type != conn.state.expecting) return conn.connectionError(write_buf, .protocol_error);
            conn.state = .running;
        }

        const max_frame_size = conn.sync.local[ie(SettingIdentifier.max_frame_size)];
        if (read_buf[header_len..].len > max_frame_size.value) return conn.connectionError(write_buf, .frame_size_error);

        //We don't buffer the entire data frame before sending it to the handler.
        //Instead, we stream the chunks as they come in, minimising memory usage
        //Every other frame type is buffered, though.
        if (frame_header.type != .data) {
            if (read_buf[header_len..].len < frame_header.length) return Message.insufficient_bytes;
        }

        //Todo: This just seems like bad protocol design
        //We're supposed to discard invalid frame types
        //But we need to receive the entire frame body(header.length) before discarding it
        //If it's a truly corrupted frame, then we might never receive the full body for it.
        //Or maybe there's a better way to do this that I'm not seeing

        @breakpoint();
        const body = read_buf[header_len .. header_len + frame_header.length];
        return switch (frame_header.type) {
            // .data => try conn.handleData(advanced_buf, frame_header),
            // .headers => try conn.handleData(advanced_buf, frame_header),
            // .priority => try conn.handlePriority(advanced_buf, frame_header),
            // .rst_stream => try conn.handleRstStream(advanced_buf, frame_header),
            .settings => conn.handleSettings(body, write_buf, &frame_header),
            // .push_promise => try conn.handlePushPromise(advanced_buf, frame_header),
            // .ping => try conn.handlePing(advanced_buf, frame_header),
            // .window_update => try conn.handleWindowUpdate(advanced_buf, frame_header),
            // .go_away => try conn.handleGoAway(advanced_buf, frame_header),

            //Unknown frames are discarded
            else => .{ .consumed = header_len + body.len, .written = 0 },
        };
    }

    pub fn streamError(conn: *Connection, err_code: RfcError, write_buf: []u8) u64 {
        //     const stream_or_connection = .{
        //         .none, .connection, .unknown, .
        //     };
        //         // .connection => {
        //         //     const header = FrameHeader.go_away;
        //         //     var payload = FramePayload.GoAway;
        //         //     payload.last_stream_id = conn.last_stream_id;

        //         //     var written = serialiseHeader(&header, write_buf);
        //         //     written += serialiseBody(payload);
        //         //     return written;
        //         // },
        //         // .stream => {
        //         //     const header = FrameHeader.stream;
        //         //     const payload = FramePayload.RstStream;
        //         // },
        //     }

        _ = err_code;
        _ = conn;
        _ = write_buf;
    }

    pub fn handleRstStream(conn: *Connection, body: []const u8, write_buf: []u8, header: *const FrameHeader) Message {
        if (header.stream_identifier == 0x00) return connectionError(conn, write_buf, .protocol_error);
        // if (conn.streams[header.stream_identifier].state == .idle) return connectionError(conn, write_buf, .protocol_error);
        if (header.length != 0x4) return connectionError(conn, write_buf, .frame_size_error);
        _ = body; // autofix
    }

    pub fn handleSettings(conn: *Connection, body: []const u8, write_buf: []u8, header: *const FrameHeader) Message {
        if (header.stream_identifier != 0x00) return conn.connectionError(write_buf, .protocol_error);

        //If each setting is 6 bytes long, we cannot have a settings frame with a length value indivisible by 6
        if ((header.length % Setting.size) != 0) return conn.connectionError(write_buf, .frame_size_error);

        //The spec is unclear about this, but I assume this is fine..
        if (header.flags > Flag.Setting.ack) pf("[WARN] Received settings frame header with unknown flags: {}\n", header);

        // Todo: Need to implement fully implement SETTINGS sync for SETTINGS ACK frames
        // This is untested
        if (header.flags == Flag.Setting.ack) {
            if (header.length != Setting.ack_payload_len) return conn.connectionError(write_buf, .frame_size_error);
            return conn.sync.acknowledgePending();
        }

        //Validate each item in the payload
        const s_bytes: []align(1) const u48 = @ptrCast(body);
        for (s_bytes[0..]) |bytes| {
            const s: Setting = @bitCast(std.mem.bigToNative(u48, bytes));
            switch (s.identifier) {
                .enable_push => {
                    if (s.value > 1) return conn.connectionError(write_buf, .protocol_error);
                    if (conn.role == .client and s.value == 1) return conn.connectionError(write_buf, .protocol_error);
                },
                .initial_window_size => if (s.value > Setting.max_initial_window_size) return conn.connectionError(write_buf, .flow_control_error),
                .max_frame_size => if (s.value < Setting.min_max_frame_size or s.value > Setting.max_max_frame_size) return conn.connectionError(write_buf, .protocol_error),
                .sentinel,
                .header_table_size,
                .max_concurrent_streams,
                => {}, //No validation needed for these
                else => continue, //Ignore unrecognised fields
            }
            conn.sync.remote[ie(s.identifier)] = s;
        }

        var ack_header = FrameHeader.settings;
        ack_header.flags = Flag.Setting.ack;

        return .{ .consumed = FrameHeader.size + body.len, .written = serialiseHeader(write_buf, &ack_header) };
    }

    pub fn handlePushPromise(conn: *Connection, buf: []u8, header: *const FrameHeader) Message {
        if (conn.sync.local_settings[ie(SettingIdentifier.enable_push)] == 0) return conn.sendError(.protocol_error);
        _ = header;
        _ = buf;
    }

    pub fn handleGoAway(conn: *Connection, out_buf: []u8, header: *const FrameHeader) !u64 {
        if (header.stream_identifier != 0) return try conn.sendError(.protocol_error);
        // Hidden case here:
        // If the receiver of the GOAWAY has sent data on streams with a higher stream identifier than what is indicated in the GOAWAY frame,
        // those streams are not or will not be processed.
        // The receiver of the GOAWAY frame can treat the streams as though they had never been created at all,
        // thereby allowing those streams to be retried later on a new connection.
        _ = out_buf;
        // _ = conn;
        unreachable;
    }

    pub fn shutdown(conn: *Connection, write_buf: []u8) u64 {
        //First, we initiate the graceful shutdown by sending a GOAWAY frame with no_error and the max last stream identifer.
        //  THis signals that we're shutting down to the peer, and lets it know to stop sending requests.
        //We wait for >=1 round trip duration to catch any stream-creation requests which were sent before the peer received our GOAWAY
        //  This way, we don't drop any in-flight requests when shutting down
        //Then, we send the final GOAWAY which contains the highest stream we saw in the last stream identifier
        //We process all pending streams held internally and close the connection
        _ = conn;
        _ = write_buf;
        // const header = FrameHeader.go_away;
        // var payload = FramePayload.GoAway;
        // payload.last_stream_identifier = std.math.maxInt(u31);
        // var written = serialiseHeader(header, write_buf);
        // return written + serialisePackedStruct(write_buf, &payload);

        // Wait for any in-flight stream-creation requests
        // Then, the final GOAWAY frame can be sent.
    }

    pub fn connectionError(conn: *Connection, write_buf: []u8, err_code: RfcError) Message {
        const go_away = FrameHeader.go_away;
        var payload = FramePayload.GoAway.default;
        payload.last_stream_id = conn.last_received_stream;
        payload.error_code = ie(err_code);

        var written = serialiseHeader(write_buf, &go_away);
        written += serialisePackedStruct(write_buf, &payload) catch unreachable;
        return .{ .consumed = Message.connection_error, .written = written };
    }
};

pub const Setting = packed struct(u48) {
    value: u32,
    identifier: SettingIdentifier,

    //The size(in bytes) of the entry according to the spec.
    //Needed because this packed struct is actually 8 bytes(64 bits) in size
    pub const size = 6;
    pub const ack_payload_len = 0;

    pub const max_initial_window_size = 0x7FFF_FFFF;
    pub const min_max_frame_size = 0x4000;
    pub const max_max_frame_size = 0xFF_FFFF; //Not a typo :)
};
//Values from RFC 9113
pub const SettingIdentifier = enum(u16) {
    sentinel = 0x0, //Not part of the spec, just here for unitialised data
    header_table_size,
    enable_push,
    max_concurrent_streams,
    initial_window_size,
    max_frame_size,
    max_header_list_size,
    _,
};
comptime {
    //Make sure that the values line up with the spec
    for (@typeInfo(SettingIdentifier).@"enum".fields, 0..7) |field, i| assert(field.value == i);
}

pub const Flag = struct {
    pub const Setting = struct {
        pub const ack = 0x01;
    };
};

pub const FrameHeader = packed struct(u72) {
    stream_identifier: u31,
    reserved: u1,
    flags: u8,
    type: Type,
    length: u24,

    pub const settings: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .settings, .length = 0 };
    pub const go_away: FrameHeader = .{ .stream_identifier = 0, .reserved = 0, .flags = 0, .type = .go_away, .length = 0 };
    pub const rst_stream: FrameHeader = .{ .stream_identifier = 0xFFFE, .reserved = 0, .flags = 0, .type = .rst_stream, .length = 4 };
    ///Size of the header according to the spec. Useful because the in-memory representation of this struct is more than the "size" of the packed struct
    pub const size = 9;

    pub const Type = enum(u8) { data = 0x00, headers = 0x01, priority = 0x02, rst_stream = 0x03, settings = 0x04, go_away = 0x07, _ };
};
pub const FramePayload = struct {
    pub const Settings = Setting;
    ///As always, the order is reversed in the packed structs to make deserialisation and serialisation easier
    pub const GoAway = packed struct(u64) {
        error_code: u32,
        last_stream_id: u31,
        reserved: u1,
        ///The GOAWAY frame is allowed to have arbitrarily long data after the payload.
        additional_debug_data: u0 = 0,

        pub const default: GoAway = .{ .error_code = 0xDEADBEEF, .last_stream_id = 0xAA_AA_AA, .reserved = 0 };
    };
};

pub fn serialiseHeader(write_buf: []u8, header: *const FrameHeader) u64 {
    const storage = std.mem.nativeToBig(u72, @bitCast(header.*));
    @memcpy(write_buf[0..frame_header_octets], std.mem.asBytes(&storage)[0..frame_header_octets]);
    return frame_header_octets;
}

pub fn parseHeader(read_buf: []const u8, header: *FrameHeader) u64 {
    if (read_buf.len < frame_header_octets) return 0; //Insufficient bytes for a header

    // const header_bytes: *align(1) const u72 = @ptrCast(bytes[0..frame_header_octets]);
    // const big_endian_header = header_bytes.*;
    // const little_endian_header = @byteSwap(big_endian_header);

    const header_bytes: *align(1) const u72 = @ptrCast(read_buf[0..frame_header_octets]);
    const parsed = std.mem.bigToNative(u72, header_bytes.*);

    header.* = @bitCast(parsed);
    return frame_header_octets;
}

pub fn serialisePackedStruct(write_buf: []u8, value_ptr: anytype) error{UnexpectedRemainer}!u64 {
    const value = comptimeDeref(value_ptr);
    const T = @TypeOf(value);
    const t_info = @typeInfo(T);
    const t_name = @typeName(T);

    if (t_info != .@"struct") @compileError("Cannot serialise non-struct type " ++ t_name);

    const backing_int = t_info.@"struct".backing_integer orelse
        @compileError("Cannot serialise non-packed struct type " ++ t_name);

    const storage = std.mem.nativeToBig(backing_int, @bitCast(value));
    const bits_in_byte = 8;
    const len_in_bytes = @divTrunc(@bitSizeOf(backing_int), bits_in_byte);
    if (len_in_bytes * bits_in_byte != @bitSizeOf(backing_int)) return error.UnexpectedRemainder;

    @memcpy(write_buf[0..len_in_bytes], std.mem.asBytes(&storage)[0..len_in_bytes]);
    return len_in_bytes;
}

pub const Request = struct {
    // GET, POST, PUT, HEAD, CONNECT
    method: []const u8,
    host: []const u8,
    content_length: u64,
    path: []const u8,
    data: []const u8,

    pub const empty: Request = .{ .method = "", .path = "", .host = "", .content_length = 0, .data = "" };
};

pub fn main() !void {
    const socket = try platform.socket(true);
    try platform.bindAndListen(socket, try .parse("127.0.0.1", 3000));

    var conn = Connection.closed;
    const settings = Connection.Sync.defaults;

    const buf_size = comptime settings[ie(SettingIdentifier.max_frame_size)] * 2;
    var ring = try MagicRing.init(buf_size);
    var write_buf_raw: [buf_size]u8 = undefined;
    const write_buf = write_buf_raw[0..];

    const fd = (try platform.accept(socket)).handle;
    const message_len = try platform.read(fd, try ring.slice(0, server_handshake_bytes));
    try expect(message_len == server_handshake_bytes);
    const response = conn.handshake(.server, try ring.slice(0, message_len), write_buf, &settings);
    if (response.is_connection_error()) @panic("Invalid preface");
    _ = try platform.write(fd, write_buf[0..response.written]);

    var head: u64 = 0;
    var tail: u64 = 0;
    var should_run: bool = true;
    while (should_run) {
        const buffered = head -% tail;
        @breakpoint();
        head +%= try platform.read(fd, try ring.slice(head, ring.size - buffered));

        while (head -% tail > 0) {
            const read_buf = try ring.slice(tail, head -% tail);
            const message = conn.recv(read_buf, write_buf);
            if (message.is_insufficient_bytes_error()) break;
            if (message.is_connection_error()) should_run = false;

            tail +%= message.consumed;

            if (message.written == 0 and !message.is_connection_error())
                pf("[INFO] Discarding invalid frame with size {} bytes\n", message.consumed);

            try platform.write(fd, write_buf[0..message.written]);
        }
    }
}

//For tests
const client_preface_and_settings = [_]u8{
    // PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n
    0x50, 0x52, 0x49, 0x20, 0x2a, 0x20, 0x48, 0x54,
    0x54, 0x50, 0x2f, 0x32, 0x2e, 0x30, 0x0d, 0x0a,
    0x0d, 0x0a, 0x53, 0x4d, 0x0d, 0x0a, 0x0d, 0x0a,
    // SETTINGS frame header (length=36, type=4, flags=0, stream=0)
    0x00, 0x00, 0x24, 0x04, 0x00, 0x00, 0x00, 0x00,
    0x00,
    // HEADER_TABLE_SIZE = 4096
    0x00, 0x01, 0x00, 0x00, 0x10, 0x00,
    // ENABLE_PUSH = 0
    0x00,
    0x02, 0x00, 0x00, 0x00, 0x01,
    // MAX_CONCURRENT_STREAMS = 100
    0x00, 0x03, 0x00,
    0x00, 0x00, 0x64,
    // INITIAL_WINDOW_SIZE = 65535
    0x00, 0x04, 0x00, 0x00, 0xff,
    0xff,
    // MAX_FRAME_SIZE = 16384
    0x00, 0x05, 0x00, 0x00, 0x40, 0x00,
    // MAX_HEADER_LIST_SIZE = 65535
    0x00,
    0x06, 0x00, 0x00, 0xff, 0xff,
};
test "parse Header" {}
test "serialise header" {}
test "server handshake" {
    var conn = Connection.closed;
    const expected_preface: []const u8 = &.{ 0x00, 0x00, 0x18, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const server_preface_len = FrameHeader.size + (Setting.size * 6);

    var buf: [128]u8 = undefined;
    @memcpy(buf[0..client_preface_msg.len], client_preface_msg);

    const len = try conn.handshake(buf[0..], .server);

    expect(len == server_preface_len) catch |err| {
        pf2("LEN: {}\nSERVER: {}\n", len, server_preface_len);
        return err;
    };
    // try expect(std.mem.eql(u8, buf[0..expected_preface.len], expected_preface));
    try expect(conn.state == .expecting);
    _ = expected_preface;
}
test "client handshake" {}
test "expecting frame" {}
test "settings frame" {}
test "connection error" {}
