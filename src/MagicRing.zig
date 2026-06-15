//! Based on Fabian Giesen's "magic ring" trick - https://fgiesen.wordpress.com/2012/07/21/the-magic-ring-buffer/
//!
//! This ring buffer avoids needing to implement ring-wrapping logic by creating multiple copies of the same physical memory
//! in contiguous virtual memory pages.
//! Masks are used to keep the indexes within bounds.
//!
//! After initializing the ring, you can treat the buffer as an infinitely long slice --
//! with the caveat that the max size of a write/read is the ring size...
//!
//! Get a slice with `ring.slice` (the index given does not have to be in bounds), and read/write as usual.
//!
//! ```
//! const std = @import("std");
//! var ring = MagicRing.init(4096); //Must be page-aligned.
//! const slice = ring.slice(8192, 2); //The Index can be outside the range
//! const slice2 = ring.slice(16384, 2);
//! slice[0] = 'a';
//! std.testing.expectEqual(slice[0], slice2[0]);
//! ```

const std = @import("std");
const plt = @import("platform.zig");
const utils = @import("utils.zig");

const pf = plt.printf;
const pf0 = plt.printf0;
const linux = std.os.linux;
const chk = plt.checkLinuxError;
const trapIfFalse = utils.trapIfFalse;

const Ring = @This();
///Fd of the backing physical memory allocation for this ring
fd: i32,
///The actual size of the ring buffer.
///Use this wherever the size is needed.
size: u64,
///To prevent out-of-bounds access errors when we walk 'outside' the ring,
///This buf's len field is twice as big as the actual ring buffer
buf: []u8,
pub const empty: Ring = .{ .fd = 0, .size = 0, .buf = &.{} };

pub fn init(
    ///Page-aligned size of the buffer to be turned into a ring
    comptime ring_size: u64,
) !Ring {
    var ring = Ring.empty;
    try ring.alloc(ring_size);
    return ring;
}
pub fn alloc(
    ring: *Ring,
    ///Page-aligned size of the buffer to be turned into a ring
    comptime ring_size: u64,
) !void {
    if (ring.buf.ptr != Ring.empty.buf.ptr) {
        pf0("[ERROR] Called alloc_at with an allocation already present");
        return error.BufNotEmpty;
    }

    if ((ring_size & 0xFFF) != 0) @compileError("MagicRing alloc called with a non-page-aligned size");

    errdefer |err| pf("Something went wrong with the allocations: {}\n", err);

    //We need two copies of the ring laid contiguously in virtual memory
    const alloc_size = ring_size * 2;

    //Reserve physical memory without any virtual mapping for it.
    const mem_fd: i32 = @intCast(try chk(linux.memfd_create("magic_ring", 0)));
    _ = try chk(linux.ftruncate(mem_fd, ring_size));

    //Reserve enough virtual memory for the copies
    const addr: [*]u8 = @ptrFromInt(try chk(linux.mmap(null, alloc_size, .{}, .{ .ANONYMOUS = true, .TYPE = .SHARED }, 0, 0)));

    //Set the backing pages of the reserved virtual memory region to the physical memory
    const first = try chk(linux.mmap(addr, ring_size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED, .FIXED = true }, mem_fd, 0));
    const second = try chk(linux.mmap(addr + ring_size, ring_size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED, .FIXED = true }, mem_fd, 0));

    trapIfFalse(second - first == ring_size);
    trapIfFalse(@intFromPtr(addr) == first);

    ring.buf.ptr = addr;
    ring.buf.len = alloc_size;
    ring.size = ring_size;
    ring.fd = mem_fd;
}

pub fn slice(ring: *Ring, start: u64, len: u64) ![]u8 {
    const mask = ring.size - 1;
    if (len > ring.size) return error.OutOfBounds;
    const masked_start = start & mask;
    return ring.buf[masked_start .. masked_start + len];
}

// Test code and utilities.
// You can ignore.

pub fn printMappings() !void {
    const fd = try chk(linux.open("/proc/self/maps", .{}, 0));
    pf0("\nRead:\n");

    var read_buf: [2048]u8 = undefined;

    while (true) {
        const read = try chk(linux.read(@intCast(fd), &read_buf, read_buf.len));
        if (read == 0) break;
        pf("{s}", read_buf[0..read]);
    }
    pf0("\n\n");
}

pub fn magic_ring() !void {
    const ring_size = 4 * 1024;
    var ring = Ring.empty;

    try ring.alloc(ring_size);

    std.debug.print("Character at location {}: {}\n", .{ ring_size, ring.buf[ring_size] });
    ring.buf[0] = 'C';
    std.debug.print("Character at location {}: {}\n", .{ ring_size, ring.buf[ring_size] });

    std.debug.print("{any}\n", .{(try ring.slice(4090, 0)).len});
}

pub fn iovec() !void {
    const hello = "hello ";
    const world = "world\n";

    const iovecs = [_]std.posix.iovec_const{
        .{ .base = hello.ptr, .len = hello.len },
        .{ .base = world.ptr, .len = world.len },
    };

    _ = try chk(linux.writev(1, &iovecs, iovecs.len));
}
pub fn main() !void {
    try iovec();
    try magic_ring();
}
