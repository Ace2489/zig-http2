const http2 = require("node:http2");
const server = http2.createServer();

server.on("connection", (e) => {
  console.log("Got a connection\n" + JSON.stringify(e));
});
server.listen(3000);
