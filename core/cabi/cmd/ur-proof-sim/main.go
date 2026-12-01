// Command ur-proof-sim implements the IPC process contract of
// docs/PROTOCOL.md with the proof engine, to prove and measure the TCP
// transport before core/cmd/ultrareal-sim serves the real engine:
//
//	ur-proof-sim --listen 127.0.0.1:0 --parent-pid <pid>
//
// It prints exactly one line "ULTRAREAL_SIM_LISTEN 127.0.0.1:<port>", accepts
// one connection and exits when the connection closes, after answering
// Shutdown, or when the parent process no longer exists (checked every second).
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"

	"ultrareal/core/cabi/proofengine"
	"ultrareal/core/cabi/transport"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:0", "TCP address to listen on (loopback)")
	parentPID := flag.Int("parent-pid", 0, "exit when this process no longer exists (0 = do not watch)")
	verbose := flag.Bool("v", false, "log to stderr")
	flag.Parse()

	logger := log.New(os.Stderr, "ur-proof-sim: ", log.Lmicroseconds)
	logf := func(string, ...any) {}
	if *verbose {
		logf = logger.Printf
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	reason, err := transport.ServeIPC(ctx, transport.IPCConfig{
		Listen:      *listen,
		ParentPID:   *parentPID,
		Stdout:      os.Stdout,
		OutboxLimit: 32 << 20,
		NewEngine:   func(out *transport.Outbox) transport.Engine { return proofengine.New(out) },
		Logf:        logf,
	})
	if err != nil {
		fmt.Fprintln(os.Stderr, "ur-proof-sim:", err)
		os.Exit(1)
	}
	logf("exit: %s", reason)
}
