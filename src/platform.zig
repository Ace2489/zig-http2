const std = @import("std");
const linux = std.os.linux;
const errno = linux.errno;
const expectEqual = std.testing.expectEqual;

pub const printf = Writers.printf;
pub const printf0 = Writers.printf0;
pub const printf2 = Writers.printf2;
pub const IpAddress = std.Io.net.IpAddress;
pub const PosixAddress = std.Io.Threaded.PosixAddress;
pub const Socket = std.Io.net.Socket;
pub const addressToPosix = std.Io.Threaded.addressToPosix;
pub const addressFromPosix = std.Io.Threaded.addressFromPosix;
pub const default_kernel_backlog = std.Io.net.default_kernel_backlog;

pub const in_debug = true;

//TODO: It seems like unnecessary wrapping to return
//custom errors over the easily recognisable Linux errors
//Is there a way to comptime-magically create errors sets from the Linux error enum?
//UPDATE: NADA. Even the std uses this pattern.
//Alright, then
pub const LinuxErrors = error{
    NotPermitted,
    NoSuchFileOrDirectory,
    NoSuchProcess,
    InterruptedSyscall,
    IoError,
    NoSuchDeviceOrAddress,
    ConnectionRefused,
    HostUnreachable,
    AccessDenied,
    AddressInUse,
    BadFileDescriptor,
    InvalidArgument,
    NotASocket,
    AddressNotAvailable,
    NameTooLong,
    WouldBlock,
    UnknownError,
};

pub const PlatformErrors = error{TestExpectedEqual} || LinuxErrors;

pub const Writers = struct {
    pub fn printf0(comptime fmt: []const u8) void {
        std.debug.print(fmt, .{});
    }

    pub fn printf(comptime fmt: []const u8, arg: anytype) void {
        std.debug.print(fmt, .{arg});
    }

    pub fn printf2(comptime fmt: []const u8, arg1: anytype, arg2: anytype) void {
        std.debug.print(fmt, .{ arg1, arg2 });
    }

    pub fn panic(comptime fmt: []const u8, arg: anytype) void {
        if (in_debug) {}
        _ = fmt;
        _ = arg;
    }
};

pub fn socket(reuse_addr: bool) !i32 {
    const raw_fd = linux.socket(linux.AF.INET, linux.SOCK.STREAM, linux.IPPROTO.TCP);
    const fd: i32 = @intCast(try checkLinuxError(raw_fd));
    errdefer close(fd);

    if (reuse_addr) {
        var ReuseAddress: u32 = 1;
        const o: []const u8 = @ptrCast(&ReuseAddress);
        _ = try checkLinuxError(linux.setsockopt(fd, linux.SOL.SOCKET, linux.SO.REUSEADDR, o.ptr, @intCast(o.len)));
    }
    return @intCast(fd);
}

pub fn bindAndListen(socket_fd: i32, ip_address: IpAddress) LinuxErrors!void {
    var storage: PosixAddress = undefined;
    var addr_len = addressToPosix(&ip_address, &storage);

    _ = try checkLinuxError(linux.bind(socket_fd, &storage.any, addr_len));
    _ = try checkLinuxError(linux.listen(socket_fd, default_kernel_backlog));
    _ = try checkLinuxError(linux.getsockname(socket_fd, &storage.any, &addr_len));
}

pub fn accept(socket_fd: i32) PlatformErrors!Socket {
    var storage: PosixAddress = undefined;
    var addr_len: linux.socklen_t = @sizeOf(PosixAddress);

    const connection_fd = try checkLinuxError(linux.accept(socket_fd, &storage.any, &addr_len));

    return .{ .handle = @intCast(connection_fd), .address = addressFromPosix(&storage) };
}

pub const SocketRead = struct { length: u64, data_read: []u8, source: IpAddress };

pub fn recvFrom(socket_fd: i32, recv_buf: []u8) LinuxErrors!SocketRead {
    var storage: PosixAddress = undefined;
    var len: linux.socklen_t = @sizeOf(PosixAddress);
    const empty_recv_flags: u32 = 0;

    //TODO: There are other todos which I did not add in this platform layer.
    //I'll have to go back and find them later. :(
    //Anyway, this todo is a reminder to handle the control messages and flags from the kernel.
    //Also, detect when the buffer is too small for the message
    const recv_count = try checkLinuxError(linux.recvfrom(socket_fd, recv_buf.ptr, recv_buf.len, empty_recv_flags, &storage.any, &len));

    return .{ .length = recv_count, .data_read = recv_buf[0..recv_count], .source = addressFromPosix(&storage) };
}

pub fn write(fd: i32, buf: []const u8) LinuxErrors!void {
    var count: u64 = 0;
    while (count < buf.len) {
        count += try checkLinuxError(linux.write(fd, buf.ptr + count, buf.len - count));
    }
}

pub fn read(fd: i32, recv_buf: []u8) LinuxErrors!u64 {
    return try checkLinuxError(linux.read(fd, recv_buf.ptr, recv_buf.len));
}

pub fn close(fd: i32) void {
    switch (linux.errno(linux.close(fd))) {
        .SUCCESS, .INTR => {}, // INTR still a success, see https://github.com/ziglang/zig/issues/2425
        else => |err| {
            if (in_debug) std.debug.panic("Error closing file descriptor: {}\n", .{err});
        },
    }
}

pub fn checkLinuxError(val: u64) LinuxErrors!u64 {
    const err = errno(val);
    if (err == .SUCCESS) return val;
    return switch (err) {
        .PERM => error.NotPermitted,
        .NOENT => error.NoSuchFileOrDirectory,
        .SRCH => error.NoSuchProcess,
        .INTR => error.InterruptedSyscall,
        .IO => error.IoError,
        .NXIO => error.NoSuchDeviceOrAddress,
        .CONNREFUSED => error.ConnectionRefused,
        .HOSTUNREACH => error.HostUnreachable,
        .ACCES => error.AccessDenied,
        .ADDRINUSE => error.AddressInUse,
        .BADF => error.BadFileDescriptor,
        .INVAL => error.InvalidArgument,
        .NOTSOCK => error.NotASocket,
        .ADDRNOTAVAIL => error.AddressNotAvailable,
        .AGAIN => error.WouldBlock,
        .NAMETOOLONG => error.NameTooLong,
        else => {
            if (in_debug) std.debug.panic("Unhandled Linux error: {}\n", .{err});
            error.UnknownError;
        },
    };
}
