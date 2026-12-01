// Command ultrareal-sim is the simulation core as a child process. It
// implements the IPC process contract of docs/PROTOCOL.md:
//
//	ultrareal-sim --listen 127.0.0.1:0 --parent-pid <pid> [--pprof 127.0.0.1:6060]
//
// It prints exactly one line "ULTRAREAL_SIM_LISTEN 127.0.0.1:<port>" to
// stdout, accepts one TCP connection and exchanges frames on it. It exits
// when the connection closes, after Shutdown, when the parent process dies
// (checked every second) or on SIGINT/SIGTERM; on exit it commits pending
// save data unless persistence is disabled.
package main

import (
	"bufio"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/pprof"
	"os"
	"os/signal"
	"runtime/debug"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/wiring"
)

func main() {
	// Godot's OS.execute_with_pipe hands out the child's stderr pipe; when
	// the client drops it, the next log line would kill the process with
	// SIGPIPE (Go's default for fd 1 and 2) before it flushes Bye or commits
	// the save. Ignoring SIGPIPE turns that into a failed write.
	signal.Ignore(syscall.SIGPIPE)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, os.Args[1:], os.Stdout, os.Stderr, sim.Options{}); err != nil {
		fmt.Fprintln(os.Stderr, "ultrareal-sim:", err)
		os.Exit(1)
	}
}

func coreVersion() string {
	v := "ultrareal-core"
	if bi, ok := debug.ReadBuildInfo(); ok {
		for _, s := range bi.Settings {
			if s.Key == "vcs.revision" && len(s.Value) >= 12 {
				v += " " + s.Value[:12]
			}
		}
	}
	return v
}

// run is main without process globals, so tests can run the real server
// in-process. base supplies engine options (tests shrink terrain work).
func run(ctx context.Context, args []string, stdout, stderr io.Writer, base sim.Options) error {
	fs := flag.NewFlagSet("ultrareal-sim", flag.ContinueOnError)
	fs.SetOutput(stderr)
	listen := fs.String("listen", "127.0.0.1:0", "TCP address to listen on (loopback)")
	parentPID := fs.Int("parent-pid", 0, "exit when this process no longer exists (0 = no check)")
	pprofAddr := fs.String("pprof", "", "serve net/http/pprof on this address (e.g. 127.0.0.1:6060)")
	workers := fs.Int("workers", 0, "generation workers (0 = GOMAXPROCS-1)")
	verbose := fs.Bool("v", false, "debug logging to stderr")
	autosave := fs.Duration("autosave", sim.DefaultAutosave, "real time between autosaves of persistent worlds with changes (0 disables)")
	memLimit := fs.Int64("gomemlimit-mib", 0, "soft Go heap limit in MiB (0 = runtime default / GOMEMLIMIT env)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	level := slog.LevelInfo
	if *verbose {
		level = slog.LevelDebug
	}
	log := slog.New(slog.NewTextHandler(stderr, &slog.HandlerOptions{Level: level}))

	ctx, cancel := context.WithCancel(ctx)
	defer cancel()

	ln, err := net.Listen("tcp", *listen)
	if err != nil {
		return fmt.Errorf("listen: %w", err)
	}
	defer ln.Close()

	if *pprofAddr != "" {
		srv, err := startPprof(*pprofAddr)
		if err != nil {
			return err
		}
		defer srv.Close()
		log.Info("pprof listening", "addr", *pprofAddr)
	}

	if _, err := fmt.Fprintf(stdout, "ULTRAREAL_SIM_LISTEN %s\n", ln.Addr()); err != nil {
		return fmt.Errorf("announce: %w", err)
	}

	// Parent watchdog: cancels everything when the parent is gone.
	var wg sync.WaitGroup
	defer func() { cancel(); wg.Wait() }() // stop the watchdog before waiting for it
	if *parentPID > 0 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			t := time.NewTicker(time.Second)
			defer t.Stop()
			for {
				select {
				case <-ctx.Done():
					return
				case <-t.C:
					if !processAlive(*parentPID) {
						log.Info("parent process gone, exiting", "pid", *parentPID)
						cancel()
						return
					}
				}
			}
		}()
	}

	conn, err := acceptOne(ctx, ln)
	if err != nil {
		if ctx.Err() != nil {
			return nil // parent died or signal before a client connected
		}
		return fmt.Errorf("accept: %w", err)
	}
	ln.Close()
	if tc, ok := conn.(*net.TCPConn); ok {
		tc.SetNoDelay(true)
	}

	if *memLimit > 0 {
		debug.SetMemoryLimit(*memLimit << 20)
	}
	opts := wiring.Options(base, store.Options{})
	if opts.AutosaveInterval == 0 {
		opts.AutosaveInterval = *autosave
		if *autosave == 0 {
			opts.AutosaveInterval = -1
		}
	}
	opts.CoreVersion = coreVersion()
	if *workers > 0 {
		opts.Workers = *workers
	}
	opts.Logger = log
	eng := sim.New(opts)
	return serve(ctx, conn, eng, log)
}

// acceptOne waits for the single client connection or ctx.
func acceptOne(ctx context.Context, ln net.Listener) (net.Conn, error) {
	stop := context.AfterFunc(ctx, func() { ln.Close() })
	defer stop()
	return ln.Accept()
}

// drainTimeout bounds how long serve waits for the client's EOF after it
// half-closed the connection.
const drainTimeout = 3 * time.Second

// serve pumps frames between conn and the engine until the client
// disconnects, Shutdown is processed or ctx ends. It always closes the
// engine (committing pending saves) and the connection.
func serve(ctx context.Context, conn net.Conn, eng *sim.Engine, log *slog.Logger) error {
	readDone := make(chan error, 1)
	var draining atomic.Bool // set once serve stops: later frames are discarded
	go func() {              // reader: owned by serve, ends at the peer's EOF, an error or the drain deadline
		r := proto.NewReader(bufio.NewReaderSize(conn, 256<<10))
		for {
			if _, err := r.Next(); err != nil {
				readDone <- err
				return
			}
			if !draining.Load() {
				eng.Handle(r.Raw())
			}
		}
	}()
	writeDone := make(chan error, 1)
	go func() { // writer: ends when the engine outbox is closed and drained
		w := bufio.NewWriterSize(conn, 256<<10)
		for {
			f, err := eng.Next(context.Background())
			if err != nil {
				writeDone <- w.Flush()
				return
			}
			_, err = w.Write(f)
			eng.Recycle(f)
			for err == nil {
				f, ok := eng.TryNext()
				if !ok {
					break
				}
				_, err = w.Write(f)
				eng.Recycle(f)
			}
			if err == nil {
				err = w.Flush()
			}
			if err != nil {
				// Client gone: keep draining so the engine never blocks.
				for {
					f, err2 := eng.Next(context.Background())
					if err2 != nil {
						break
					}
					eng.Recycle(f)
				}
				writeDone <- err
				return
			}
		}
	}()

	var reason string
	var readErr error
	select {
	case readErr = <-readDone:
		reason = "client disconnected"
	case <-eng.Done():
		reason = "shutdown requested"
	case <-ctx.Done():
		reason = "stopping"
	}
	log.Info("exiting", "reason", reason)
	draining.Store(true)
	closeErr := eng.Close() // commits pending deltas, closes outbox
	conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	werr := <-writeDone // queued frames (e.g. Bye) are flushed first
	// Graceful close: closing a socket whose receive buffer still holds
	// unread client frames sends RST, and an RST can make the client's
	// kernel discard data not yet read - the Bye. So half-close (FIN after
	// the flushed frames), drain the client until its EOF (bounded), then
	// close.
	if cw, ok := conn.(interface{ CloseWrite() error }); ok && readErr == nil && werr == nil {
		if err := cw.CloseWrite(); err == nil {
			conn.SetReadDeadline(time.Now().Add(drainTimeout))
			readErr = <-readDone
		}
	}
	conn.Close()
	if readErr == nil {
		readErr = <-readDone
	}
	if closeErr != nil {
		return fmt.Errorf("closing world: %w", closeErr)
	}
	if werr != nil && !isClosedConn(werr) && reason != "client disconnected" {
		log.Warn("write", "err", werr)
	}
	if readErr != nil && !isClosedConn(readErr) && !errors.Is(readErr, io.EOF) && !errors.Is(readErr, io.ErrUnexpectedEOF) {
		log.Warn("read", "err", readErr)
	}
	return nil
}

func isClosedConn(err error) bool {
	var ne *net.OpError
	return errors.Is(err, net.ErrClosed) || errors.Is(err, syscall.EPIPE) || errors.Is(err, syscall.ECONNRESET) || errors.As(err, &ne)
}

func startPprof(addr string) (*http.Server, error) {
	ln, err := net.Listen("tcp", addr)
	if err != nil {
		return nil, fmt.Errorf("pprof listen: %w", err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/debug/pprof/", pprof.Index)
	mux.HandleFunc("/debug/pprof/cmdline", pprof.Cmdline)
	mux.HandleFunc("/debug/pprof/profile", pprof.Profile)
	mux.HandleFunc("/debug/pprof/symbol", pprof.Symbol)
	mux.HandleFunc("/debug/pprof/trace", pprof.Trace)
	srv := &http.Server{Handler: mux, ReadHeaderTimeout: 5 * time.Second}
	go srv.Serve(ln) // stopped by srv.Close in run
	return srv, nil
}
