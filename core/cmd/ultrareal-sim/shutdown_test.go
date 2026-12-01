package main

import (
	"bufio"
	"errors"
	"io"
	"net"
	"testing"
	"time"

	"ultrareal/core/proto"
)

// Regression: on Linux the Bye reply was occasionally lost. The server
// closed the socket while the client's later frames were still unread in
// its receive buffer; closing a socket with unread data sends RST, and an
// RST makes the peer's kernel discard data it has not delivered yet (Bye).
// The server must flush Bye, half-close (FIN), drain the peer until EOF
// (bounded by a timeout) and only then close.
//
// Each iteration plays a client that keeps sending frames after Shutdown
// (as the game does until it sees Bye) and reads lazily.
func TestShutdownAlwaysDeliversBye(t *testing.T) {
	iters := 150
	if testing.Short() {
		iters = 20
	}
	tick := proto.AppendMessage(nil, 0, &proto.Tick{DT: 1.0 / 60})
	var burst []byte
	for len(burst) < 32<<10 {
		burst = append(burst, tick...)
	}
	for i := range iters {
		addr, done := startInProcess(t)
		conn, err := net.DialTimeout("tcp", addr, 10*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		var out []byte
		out = proto.AppendMessage(out, 1, &proto.Hello{ProtoVersion: proto.Version})
		out = proto.AppendMessage(out, 2, &proto.Shutdown{})
		out = append(out, burst...)
		if _, err := conn.Write(out); err != nil {
			t.Fatalf("iteration %d: write: %v", i, err)
		}
		// Keep talking for a moment, like a game loop that has not seen Bye
		// yet; the server may already have closed (errors are expected).
		deadline := time.Now().Add(time.Duration(i%5) * time.Millisecond)
		for time.Now().Before(deadline) {
			conn.SetWriteDeadline(time.Now().Add(5 * time.Millisecond))
			if _, err := conn.Write(tick); err != nil {
				break
			}
		}
		conn.SetReadDeadline(time.Now().Add(20 * time.Second))
		r := proto.NewReader(bufio.NewReader(conn))
		gotBye := false
		var rerr error
		for !gotBye {
			f, err := r.Next()
			if err != nil {
				rerr = err
				break
			}
			gotBye = f.Type == proto.TypeBye
		}
		if !gotBye {
			conn.Close()
			t.Fatalf("iteration %d: no Bye (read error %v)", i, rerr)
		}
		// A graceful close: after Bye the server half-closes and drains, so
		// frames the client still sends are absorbed (no RST) and the
		// client reads a clean EOF.
		for range 8 {
			conn.SetWriteDeadline(time.Now().Add(time.Second))
			if _, err := conn.Write(tick); err != nil {
				t.Fatalf("iteration %d: write after Bye: %v (server reset the connection)", i, err)
			}
			time.Sleep(time.Millisecond)
		}
		if _, err := r.Next(); !errors.Is(err, io.EOF) {
			t.Fatalf("iteration %d: after Bye want EOF, got %v", i, err)
		}
		conn.Close()
		select {
		case err := <-done:
			if err != nil {
				t.Fatalf("iteration %d: run: %v", i, err)
			}
		case <-time.After(20 * time.Second):
			t.Fatalf("iteration %d: server did not exit", i)
		}
	}
}
