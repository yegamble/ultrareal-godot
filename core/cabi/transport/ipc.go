package transport

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"sync"
	"time"
)

// ListenLinePrefix starts the single line an IPC server prints to stdout
// (docs/PROTOCOL.md, "IPC process contract").
const ListenLinePrefix = "ULTRAREAL_SIM_LISTEN "

// IPCConfig configures ServeIPC.
type IPCConfig struct {
	Listen      string        // e.g. "127.0.0.1:0"
	ParentPID   int           // exit when this process is gone; 0 = do not watch
	ParentCheck time.Duration // poll interval for ParentPID; 0 = 1s
	Stdout      io.Writer     // receives the listen line
	OutboxLimit int           // backpressure threshold in bytes
	NewEngine   NewEngineFunc
	Logf        func(format string, args ...any) // optional
}

// ExitReason tells why ServeIPC returned.
type ExitReason string

// Reasons reported by ServeIPC.
const (
	ExitShutdown   ExitReason = "shutdown frame"
	ExitConnClosed ExitReason = "connection closed"
	ExitParentGone ExitReason = "parent process gone"
	ExitCanceled   ExitReason = "context canceled"
)

// ServeIPC implements the IPC process contract: listen, print the listen
// line, accept exactly one connection, and serve frames on it until the
// connection closes, a Shutdown frame has been answered, the parent process
// disappears or ctx is canceled.
func ServeIPC(ctx context.Context, cfg IPCConfig) (ExitReason, error) {
	logf := cfg.Logf
	if logf == nil {
		logf = func(string, ...any) {}
	}
	ln, err := net.Listen("tcp", cfg.Listen)
	if err != nil {
		return "", fmt.Errorf("listen %s: %w", cfg.Listen, err)
	}
	defer ln.Close()
	if _, err := fmt.Fprintf(cfg.Stdout, "%s%s\n", ListenLinePrefix, ln.Addr()); err != nil {
		return "", fmt.Errorf("print listen line: %w", err)
	}

	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	if cfg.ParentPID > 0 {
		every := cfg.ParentCheck
		if every <= 0 {
			every = time.Second
		}
		go watchParent(ctx, cfg.ParentPID, every, func() { cancel(errParentGone) })
	}
	// Unblock Accept when ctx ends.
	stop := context.AfterFunc(ctx, func() { ln.Close() })
	conn, err := ln.Accept()
	stop()
	if err != nil {
		if ctx.Err() != nil {
			return reasonOf(ctx), nil
		}
		return "", fmt.Errorf("accept: %w", err)
	}
	ln.Close() // exactly one connection
	logf("connection from %s", conn.RemoteAddr())
	return serveConn(ctx, cancel, conn, cfg), nil
}

var errParentGone = errors.New("parent gone")
var errShutdown = errors.New("shutdown")
var errConnClosed = errors.New("conn closed")

func reasonOf(ctx context.Context) ExitReason {
	switch context.Cause(ctx) {
	case errParentGone:
		return ExitParentGone
	case errShutdown:
		return ExitShutdown
	case errConnClosed:
		return ExitConnClosed
	}
	return ExitCanceled
}

func serveConn(ctx context.Context, cancel context.CancelCauseFunc, conn net.Conn, cfg IPCConfig) ExitReason {
	out := NewOutbox(cfg.OutboxLimit)
	eng := cfg.NewEngine(out)
	defer conn.Close()

	var wg sync.WaitGroup
	wg.Add(2)
	// Reader: frames -> engine. Owned by serveConn, ends on read error or Shutdown.
	go func() {
		defer wg.Done()
		for {
			frame, err := ReadFrame(conn)
			if err != nil {
				cancel(errConnClosed)
				return
			}
			isShutdown := FrameType(frame) == TypeShutdown
			eng.Handle(frame)
			if isShutdown {
				// Stop production, let the writer flush the reply, then exit.
				eng.Close()
				out.Close()
				return
			}
		}
	}()
	// Writer: outbox -> conn. Ends when the outbox is closed and drained, or ctx ends.
	go func() {
		defer wg.Done()
		buf := make([]byte, 1<<20)
		for {
			for {
				p := out.Pending()
				if p == 0 {
					break
				}
				if p > len(buf) {
					buf = make([]byte, p)
				}
				n := out.PollInto(buf)
				if _, err := conn.Write(buf[:n]); err != nil {
					cancel(errConnClosed)
					return
				}
			}
			if out.drained() {
				cancel(errShutdown)
				return
			}
			select {
			case <-out.Ready():
			case <-ctx.Done():
				return
			}
		}
	}()

	<-ctx.Done()
	reason := reasonOf(ctx)
	eng.Close()
	out.Close()
	conn.Close() // unblocks a reader or writer stuck in I/O
	wg.Wait()
	return reason
}

// drained reports whether the outbox is closed and empty.
func (o *Outbox) drained() bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.closed && o.head == len(o.frames)
}
