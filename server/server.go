package main

import (
	"fmt"
	"net/http"

	"golang.org/x/net/http2"
	"golang.org/x/net/http2/h2c"
)

func main() {
	mux := http.NewServeMux()

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "proto: %s\n", r.Proto)
	})

	h2s := &http2.Server{}

	server := &http.Server{
		Addr:    ":3000",
		Handler: h2c.NewHandler(mux, h2s),
	}

	fmt.Println("Listening on :3000 (h2c)")
	if err := server.ListenAndServe(); err != nil {
		panic(err)
	}
}
