// Command clawlens-bridge serves a private loopback endpoint.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"clawlens/bridge"
)

func main() {
	log.SetFlags(0)
	if len(os.Args) != 3 {
		log.Fatal("usage: clawlens-bridge init|serve /path/to/private.json")
	}
	switch os.Args[1] {
	case "init":
		if err := bridge.Initialize(os.Args[2]); err != nil {
			log.Fatal(err)
		}
		fmt.Println("Created private configuration. Set Agent and GatewayToken before starting.")
		return
	case "serve":
	default:
		log.Fatal("expected init or serve")
	}
	settings, err := bridge.LoadConfig(os.Args[2])
	if err != nil {
		log.Fatal(err)
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:8787")
	if err != nil {
		log.Fatal("could not listen on local port 8787")
	}
	handler, err := bridge.New(settings)
	if err != nil {
		log.Fatal(err)
	}
	defer handler.Close()
	service := &http.Server{
		Handler: handler, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 15 * time.Second, WriteTimeout: 60 * time.Second,
		IdleTimeout: 60 * time.Second, MaxHeaderBytes: 8192, ErrorLog: log.New(io.Discard, "", 0),
	}
	stop, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()
	go func() {
		<-stop.Done()
		ctx, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		_ = service.Shutdown(ctx)
	}()
	log.Println("Listening on loopback port 8787. Use a private HTTPS reverse proxy.")
	if err := service.Serve(listener); !errors.Is(err, http.ErrServerClosed) {
		log.Fatal("bridge stopped")
	}
}
