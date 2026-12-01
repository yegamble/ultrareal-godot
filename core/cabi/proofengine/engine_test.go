package proofengine

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"math"
	"sync"
	"testing"
	"time"

	"ultrareal/core/world"
)

// recSink records frames; Push never blocks.
type recSink struct {
	mu     sync.Mutex
	frames [][]byte
	notify chan struct{}
}

func newRecSink() *recSink { return &recSink{notify: make(chan struct{}, 1024)} }

func (s *recSink) Push(_ context.Context, f []byte) error { s.PushReply(f); return nil }
func (s *recSink) PushReply(f []byte) {
	s.mu.Lock()
	s.frames = append(s.frames, f)
	s.mu.Unlock()
	select {
	case s.notify <- struct{}{}:
	default:
	}
}

func (s *recSink) waitN(t *testing.T, n int) [][]byte {
	t.Helper()
	deadline := time.After(5 * time.Second)
	for {
		s.mu.Lock()
		if len(s.frames) >= n {
			out := append([][]byte(nil), s.frames...)
			s.mu.Unlock()
			return out
		}
		s.mu.Unlock()
		select {
		case <-s.notify:
		case <-deadline:
			t.Fatalf("timed out waiting for %d frames", n)
		}
	}
}

func frame(typ uint16, req uint32, payload ...byte) []byte {
	f := newFrame(typ, req, len(payload))
	copy(f[headerSize:], payload)
	return f
}

func le32(v uint32) []byte { return binary.LittleEndian.AppendUint32(nil, v) }

// Golden vectors: exact bytes of Hello and HelloAck per docs/PROTOCOL.md.
func TestHelloGolden(t *testing.T) {
	hello := frame(TypeHello, 7, le32(1)...)
	if got, want := hex.EncodeToString(hello), "0c000000010000000700000001000000"; got != want {
		t.Fatalf("Hello = %s, want %s", got, want)
	}
	s := newRecSink()
	e := New(s)
	defer e.Close()
	e.Handle(hello)
	ack := s.waitN(t, 1)[0]
	// len=8+4+4+2+24=42 (0x2a), type 0x81, flags 0, req 7, proto 1, gen (world.GenVersion), str.
	want := "2a000000810000000700000001000000" + hex.EncodeToString(le32(world.GenVersion)) + "1800" + hex.EncodeToString([]byte(CoreVersion))
	if got := hex.EncodeToString(ack); got != want {
		t.Fatalf("HelloAck = %s\nwant       %s", got, want)
	}
}

func TestVersionMismatchIgnoresRest(t *testing.T) {
	s := newRecSink()
	e := New(s)
	defer e.Close()
	e.Handle(frame(TypeHello, 1, le32(2)...))
	e.Handle(frame(TypeEcho, 2, 1, 2, 3))
	e.Handle(frame(TypeHello, 3, le32(1)...))
	e.Handle(frame(TypeEcho, 4, 9))
	got := s.waitN(t, 3)
	if typ, req, p := header(got[0]); typ != TypeHelloAck || req != 1 || binary.LittleEndian.Uint32(p) != ProtoVersion {
		t.Fatalf("first reply %x", got[0])
	}
	if typ, req, _ := header(got[1]); typ != TypeHelloAck || req != 3 {
		t.Fatalf("echo answered after version mismatch: %x", got[1])
	}
	if typ, req, p := header(got[2]); typ != TypeEchoReply || req != 4 || !bytes.Equal(p, []byte{9}) {
		t.Fatalf("echo after renegotiation: %x", got[2])
	}
}

func TestEchoAndUnknownAndShutdown(t *testing.T) {
	s := newRecSink()
	e := New(s)
	defer e.Close()
	e.Handle(frame(0x7E, 1, 1))  // unknown: ignored
	e.Handle(frame(TypeEcho, 5)) // empty payload
	e.Handle(frame(TypeShutdown, 6))
	got := s.waitN(t, 2)
	if !bytes.Equal(got[0], frame(TypeEchoReply, 5)) || !bytes.Equal(got[1], frame(TypeBye, 6)) {
		t.Fatalf("got %x", got)
	}
}

func TestGenerateBlobs(t *testing.T) {
	s := newRecSink()
	e := New(s)
	defer e.Close()
	const count, nfloats, seed = 5, 1000, 12345
	e.Handle(frame(TypeGenerate, 77, append(append(le32(count), le32(nfloats)...), le32(seed)...)...))
	got := s.waitN(t, count)
	for i, f := range got {
		typ, req, p := header(f)
		if typ != TypeBlob || req != 0 || len(p) != 16+4*nfloats {
			t.Fatalf("blob %d: type %x req %d len %d", i, typ, req, len(p))
		}
		gen, seq := binary.LittleEndian.Uint32(p), binary.LittleEndian.Uint32(p[4:])
		if gen != 77 || seq != uint32(i) || binary.LittleEndian.Uint32(p[8:]) != seed {
			t.Fatalf("blob %d header: gen %d seq %d", i, gen, seq)
		}
		for k := range uint32(nfloats) {
			v := math.Float32frombits(binary.LittleEndian.Uint32(p[16+4*k:]))
			if v != BlobValue(seed, seq, k) {
				t.Fatalf("blob %d value %d = %v", i, k, v)
			}
		}
	}
}

func TestBlobValueExact(t *testing.T) {
	// Values must be exactly representable so GDScript can recompute them.
	for _, k := range []uint32{0, 1, 1 << 19, 1<<20 - 1, math.MaxUint32} {
		v := BlobValue(math.MaxUint32, math.MaxUint32, k)
		if float64(v)*8 != math.Trunc(float64(v)*8) || v < 0 || v >= 1<<17 {
			t.Fatalf("BlobValue(..., %d) = %v not exact", k, v)
		}
	}
	if BlobValue(1, 2, 3) != float32((1+2*7919+3*31)%(1<<20))*0.125 {
		t.Fatal("formula drift")
	}
}

func TestStressAndStats(t *testing.T) {
	s := newRecSink()
	e := New(s)
	e.Handle(frame(TypeStress, 1, append(append([]byte{1}, le32(8)...), le32(200)...)...))
	time.Sleep(100 * time.Millisecond)
	e.Handle(frame(TypeGetStats, 2))
	e.Handle(frame(TypeStress, 3, append(append([]byte{0}, le32(0)...), le32(0)...)...))
	got := s.waitN(t, 3)
	e.Close()
	if typ, _, _ := header(got[0]); typ != TypeStressAck {
		t.Fatalf("no stress ack: %x", got[0])
	}
	typ, req, p := header(got[1])
	if typ != TypeStats || req != 2 {
		t.Fatalf("stats header %x %d", typ, req)
	}
	n := binary.LittleEndian.Uint16(p)
	var st struct {
		NumGC      uint32 `json:"num_gc"`
		StressBts  uint64 `json:"stress_alloc_bytes"`
		Goroutines int    `json:"goroutines"`
	}
	if err := json.Unmarshal(p[2:2+n], &st); err != nil {
		t.Fatal(err)
	}
	if st.StressBts == 0 {
		t.Fatalf("stress goroutine allocated nothing: %+v", st)
	}
}

func BenchmarkEncodeBlob300K(b *testing.B) {
	b.ReportAllocs()
	b.SetBytes(76800 * 4)
	for i := range b.N {
		_ = encodeBlob(1, uint32(i), 7, 76800)
	}
}
