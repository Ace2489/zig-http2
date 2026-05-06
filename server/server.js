const http2 = require("node:http2");
const server = http2.createServer();

server.listen(3000);

// func main() {

// 	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
// 		fmt.Fprint(w, "Hello world")
// 	})
// 	h2s := &http2.Server{}
// 	h1s := &http.Server{
// 		Addr:    ":3000",
// 		Handler: h2c.NewHandler(handler, h2s),
// 	}
// 	log.Fatal(h1s.ListenAndServe())

// }
