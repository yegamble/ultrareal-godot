package transport

import (
	"bufio"
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"strings"
	"sync"
	"testing"
	"time"
)

func mkFrame(typ uint16, req uint32, payload int) []byte {
	f := make([]byte, HeaderSize+payload)
	binary.LittleEndian.PutUint32(f, uint32(len(f)-4))
	binary.LittleEndian.PutUint16(f[4:], typ)
	binary.LittleEndian.PutUint32(f[8:], req)
	for i := range payload {
		f[HeaderSize+i] = byte(i)
	}
	return f
}

func TestCheckFrame(t *testing.T) {
	good := mkFrame(1, 7, 4)
	badPrefix := mkFrame(1, 7, 4)
	badPrefix[0]++
	tests := []struct {
		name string
		in   []byte
		ok   bool
	}{
		{"valid", good, true},
		{"empty payload", mkFrame(7, 0, 0), true},
		{"too short", good[:11], false},
		{"prefix mismatch", badPrefix, false},
		{"nil", nil, false},
	}
	for _, tc := range tests {
		err := CheckFrame(tc.in)
		if (err == nil) != tc.ok {
			t.Errorf("%s: err=%v, want ok=%v", tc.name, err, tc.ok)
		}
		if err != nil && !errors.Is(err, ErrFrame) {
			t.Errorf("%s: error %v does not wrap ErrFrame", tc.name, err)
		}
	}
}

func TestReadFrame(t *testing.T) {
	a, b := mkFrame(1, 1, 3), mkFrame(2, 2, 1000)
	r := bytes.NewReader(append(append([]byte{}, a...), b...))
	for _, want := range [][]byte{a, b} {
		got, err := ReadFrame(r)
		if err != nil || !bytes.Equal(got, want) {
			t.Fatalf("ReadFrame = %x, %v; want %x", got, err, want)
		}
	}
	if _, err := ReadFrame(r); !errors.Is(err, io.EOF) {
		t.Fatalf("at end: %v, want EOF", err)
	}
	var huge [4]byte
	binary.LittleEndian.PutUint32(huge[:], MaxFrame)
	if _, err := ReadFrame(bytes.NewReader(huge[:])); !errors.Is(err, ErrFrame) {
		t.Fatalf("oversize: %v, want ErrFrame", err)
	}
}

func FuzzReadFrame(f *testing.F) {
	f.Add(mkFrame(1, 2, 3))
	f.Add([]byte{0xff, 0xff, 0xff, 0xff})
	f.Fuzz(func(t *testing.T, b []byte) {
		fr, err := ReadFrame(bytes.NewReader(b))
		if err == nil {
			if cerr := CheckFrame(fr); cerr != nil {
				t.Fatalf("ReadFrame accepted a frame CheckFrame rejects: %v", cerr)
			}
		}
	})
}

func TestOutboxOrderAndPartialPoll(t *testing.T) {
	o := NewOutbox(1 << 20)
	frames := [][]byte{mkFrame(1, 1, 10), mkFrame(2, 2, 20), mkFrame(3, 3, 30)}
	for _, f := range frames {
		if err := o.Push(context.Background(), f); err != nil {
			t.Fatal(err)
		}
	}
	if got := o.Pending(); got != len(frames[0]) {
		t.Fatalf("Pending = %d, want %d", got, len(frames[0]))
	}
	// Room for the first two frames only: exactly those come out, whole.
	dst := make([]byte, len(frames[0])+len(frames[1])+5)
	n := o.PollInto(dst)
	if want := append(append([]byte{}, frames[0]...), frames[1]...); !bytes.Equal(dst[:n], want) {
		t.Fatalf("first poll wrong: %d bytes", n)
	}
	if n := o.PollInto(make([]byte, 3)); n != 0 {
		t.Fatalf("poll into too-small buffer wrote %d", n)
	}
	n = o.PollInto(dst[:cap(dst)])
	if !bytes.Equal(dst[:n], frames[2]) {
		t.Fatal("second poll wrong")
	}
	if o.Pending() != 0 || o.PollInto(dst) != 0 {
		t.Fatal("outbox not empty")
	}
}

func TestOutboxBackpressure(t *testing.T) {
	o := NewOutbox(100)
	ctx := context.Background()
	if err := o.Push(ctx, mkFrame(1, 0, 200)); err != nil { // oversize admitted when empty
		t.Fatal(err)
	}
	pushed := make(chan error, 1)
	go func() { pushed <- o.Push(ctx, mkFrame(2, 0, 10)) }()
	select {
	case err := <-pushed:
		t.Fatalf("Push did not block over the limit (err=%v)", err)
	case <-time.After(50 * time.Millisecond):
	}
	o.PushReply(mkFrame(3, 0, 0)) // replies never block
	o.PollInto(make([]byte, 1000))
	select {
	case err := <-pushed:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("Push still blocked after drain")
	}
	// Cancellation and Close release blocked producers.
	o.PushReply(mkFrame(1, 0, 200)) // over the limit again
	cctx, cancel := context.WithCancel(ctx)
	go func() { time.Sleep(20 * time.Millisecond); cancel() }()
	if err := o.Push(cctx, mkFrame(2, 0, 10)); !errors.Is(err, context.Canceled) {
		t.Fatalf("canceled push: %v", err)
	}
	go func() { time.Sleep(20 * time.Millisecond); o.Close() }()
	if err := o.Push(ctx, mkFrame(2, 0, 10)); !errors.Is(err, ErrClosed) {
		t.Fatalf("push after close: %v", err)
	}
	o.Close() // idempotent
}

func TestOutboxConcurrent(t *testing.T) {
	o := NewOutbox(4096)
	const producers, each = 4, 500
	var wg sync.WaitGroup
	for p := range producers {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range each {
				if err := o.Push(context.Background(), mkFrame(uint16(p), uint32(i), i%300)); err != nil {
					t.Error(err)
					return
				}
			}
		}()
	}
	next := make([]uint32, producers) // per-producer order must be preserved
	buf := make([]byte, 1500)
	got := 0
	for got < producers*each {
		n := o.PollInto(buf)
		for off := 0; off < n; {
			f := buf[off:]
			size := int(binary.LittleEndian.Uint32(f)) + 4
			p, req := binary.LittleEndian.Uint16(f[4:]), binary.LittleEndian.Uint32(f[8:])
			if req != next[p] {
				t.Fatalf("producer %d: got req %d, want %d", p, req, next[p])
			}
			next[p]++
			off += size
			got++
		}
		if n == 0 {
			select {
			case <-o.Ready():
			case <-time.After(5 * time.Second):
				t.Fatal("stalled")
			}
		}
	}
	wg.Wait()
}

// echoEngine replies to every frame with the same bytes and, on type 0x10,
// pushes 3 background frames.
type echoEngine struct {
	out *Outbox
	wg  sync.WaitGroup
}

func (e *echoEngine) Handle(f []byte) {
	e.out.PushReply(f)
	if FrameType(f) == 0x10 {
		e.wg.Add(1)
		go func() {
			defer e.wg.Done()
			for i := range 3 {
				_ = e.out.Push(context.Background(), mkFrame(0x11, uint32(i), 64<<10))
			}
		}()
	}
}
func (e *echoEngine) Close() { e.wg.Wait() }

func startIPC(t *testing.T, ctx context.Context, parentPID int) (net.Conn, <-chan ExitReason) {
	t.Helper()
	pr, pw := io.Pipe()
	done := make(chan ExitReason, 1)
	go func() {
		r, err := ServeIPC(ctx, IPCConfig{
			Listen: "127.0.0.1:0", ParentPID: parentPID, ParentCheck: 20 * time.Millisecond,
			Stdout: pw, OutboxLimit: 1 << 20,
			NewEngine: func(o *Outbox) Engine { return &echoEngine{out: o} },
		})
		if err != nil {
			t.Error(err)
		}
		done <- r
	}()
	line, err := bufio.NewReader(pr).ReadString('\n')
	if err != nil || !strings.HasPrefix(line, ListenLinePrefix) {
		t.Fatalf("listen line %q, %v", line, err)
	}
	go io.Copy(io.Discard, pr)
	if parentPID != 0 && parentPID != selfPID() {
		return nil, done
	}
	conn, err := net.Dial("tcp", strings.TrimSpace(strings.TrimPrefix(line, ListenLinePrefix)))
	if err != nil {
		t.Fatal(err)
	}
	return conn, done
}

func waitReason(t *testing.T, done <-chan ExitReason, want ExitReason) {
	t.Helper()
	select {
	case r := <-done:
		if r != want {
			t.Fatalf("exit reason %q, want %q", r, want)
		}
	case <-time.After(5 * time.Second):
		t.Fatalf("server did not exit (want %q)", want)
	}
}

func TestServeIPCRoundTripAndShutdown(t *testing.T) {
	conn, done := startIPC(t, context.Background(), selfPID())
	defer conn.Close()
	req := mkFrame(0x10, 42, 100)
	if _, err := conn.Write(req); err != nil {
		t.Fatal(err)
	}
	got, err := ReadFrame(conn)
	if err != nil || !bytes.Equal(got, req) {
		t.Fatalf("echo mismatch: %v", err)
	}
	for i := range 3 {
		f, err := ReadFrame(conn)
		if err != nil || FrameType(f) != 0x11 || len(f) != HeaderSize+64<<10 {
			t.Fatalf("push %d: type %x len %d err %v", i, FrameType(f), len(f), err)
		}
	}
	bye := mkFrame(TypeShutdown, 9, 0)
	conn.Write(bye)
	if f, err := ReadFrame(conn); err != nil || !bytes.Equal(f, bye) {
		t.Fatalf("shutdown reply: %v", err)
	}
	waitReason(t, done, ExitShutdown)
	if _, err := ReadFrame(conn); err == nil {
		t.Fatal("connection still open after shutdown")
	}
}

func TestServeIPCConnClosed(t *testing.T) {
	conn, done := startIPC(t, context.Background(), 0)
	conn.Close()
	waitReason(t, done, ExitConnClosed)
}

func TestServeIPCParentGone(t *testing.T) {
	// A pid that does not exist: the server must exit before any connection.
	_, done := startIPC(t, context.Background(), deadPID(t))
	waitReason(t, done, ExitParentGone)
}
