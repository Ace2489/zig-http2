const std = @import("std");

const N = union(enum) {
    string,
    int: i32,
};
pub fn main() !void {
    const num = N{ .int = 45 };

    if (45 == num.int) std.debug.print("{}", .{num});
}
//     const server = Server.init();

//     server.handle("/", handler);

//     server.loop();
// }
// fn loop(){
//     var io:Io = .init();
//     while(true){
//         setup();
//         const new_connections = select{listenerFd};
//         const conns_with_new_messages = select{server.connections};
//         if (newCOnnections)|conn|{server.connections.append(conn);};
//         for (conns_with_new_messages)|conn|{
//             server.handle(io, fd);
//         }
//         io.submitNewWork();
//         io.tick();
//     }
// }

// fn handle(fd:i32, io:Io)!void{
//     const bytes = waitOn(io.queue(linux.read(fd)));

//     var buffer:[1024]u8 = undefined;

//     const events = try h2.run(io, bytes, buffer[0..]);

//     if (events.err)|err|{
//         switch(err){
//             protocolError => waitOn(io.queue(linux.write(fd, buffer[0..events.response_len])),
//             streamError => waitOn(io.queue(linux.write(fd, buffer[0..events.response_len])),
//             other=>waitOn(io.queue(linux.write(fd, buffer[0..events.response_len])),
//         }
//     }

//     return;
// }

// fn (h *h2) run(io:Io, message_bytes:[]const u8, buffer:[]u8){
//     const req = parseH2Req(bytes);

//     var index = 0;

//     //This doesn't look right. The scheduler decides which streams to run
//     //All we do is provide a way for it to park streams which would block until they are done
//     for (h2.open_streams)|stream| {
//         index = stream.tick(io, buffer[index..]);
//     }

//     assert(buffer.len > 16);
//     return buffer[0..index];
// }

// fn (s *Stream) tick(io:Io, buffer:[]u8){
//     const stf = doNonBlock();
//     const blocked = waitOn(io.queue(work));
//     const bytes = h2.response_bytes(blocked);

//     @memcpy(buffer[0..bytes.len], bytes)
//     return bytes.len;
// }
