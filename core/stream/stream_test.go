package stream

import (
	"context"
	"math"
	"runtime"
	"slices"
	"sync"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// fakeGen encodes a tiny ChunkData carrying the key, optionally blocking.
type fakeGen struct {
	mu      sync.Mutex
	order   []Key
	secs    []Sections    // per generated job, like order
	nothing Sections      // updates of exactly these sections produce no frame
	gate    chan struct{} // if non-nil, each job waits for a token
	started chan Key
	ctxErrs int
}

func (f *fakeGen) gen(ctx context.Context, k Key, secs Sections, buf []byte) ([]byte, error) {
	if f.started != nil {
		select {
		case f.started <- k:
		case <-ctx.Done():
			return buf, ctx.Err()
		}
	}
	if f.gate != nil {
		select {
		case <-f.gate:
		case <-ctx.Done():
			f.mu.Lock()
			f.ctxErrs++
			f.mu.Unlock()
			return buf, ctx.Err()
		}
	}
	f.mu.Lock()
	f.order = append(f.order, k)
	f.secs = append(f.secs, secs)
	nothing := f.nothing != 0 && secs == f.nothing
	f.mu.Unlock()
	if nothing {
		return buf, nil
	}
	d := uint8(0)
	if k.Detail {
		d = 1
	}
	return proto.AppendMessage(buf, 0, &proto.ChunkData{CX: k.Coord.X, CZ: k.Coord.Z, LOD: k.LOD, Detail: d}), nil
}

func dropFrame(c world.ChunkCoord, buf []byte) []byte {
	return proto.AppendMessage(buf, 0, &proto.ChunkDrop{CX: c.X, CZ: c.Z})
}

// client mirrors what a client would hold after applying frames in order.
type client struct {
	chunks map[world.ChunkCoord]Key
	data   int
	drops  int
}

func newClient() *client { return &client{chunks: map[world.ChunkCoord]Key{}} }

func (c *client) apply(t *testing.T, f []byte) {
	t.Helper()
	fr, _, err := proto.ParseFrame(f)
	if err != nil {
		t.Fatal(err)
	}
	m, err := proto.Decode(fr)
	if err != nil {
		t.Fatal(err)
	}
	switch m := m.(type) {
	case *proto.ChunkData:
		c.chunks[world.ChunkCoord{X: m.CX, Z: m.CZ}] = Key{Coord: world.ChunkCoord{X: m.CX, Z: m.CZ}, LOD: m.LOD, Detail: m.Detail == 1}
		c.data++
	case *proto.ChunkDrop:
		k := world.ChunkCoord{X: m.CX, Z: m.CZ}
		if _, ok := c.chunks[k]; !ok {
			t.Fatalf("drop for chunk %v the client does not have", k)
		}
		delete(c.chunks, k)
		c.drops++
	}
}

func (c *client) drain(t *testing.T, o *Outbox) {
	t.Helper()
	for {
		f, ok := o.TryNext()
		if !ok {
			return
		}
		c.apply(t, f)
		o.Recycle(f)
	}
}

func waitFor(t *testing.T, what string, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(20 * time.Second)
	for !cond() {
		if time.Now().After(deadline) {
			t.Fatalf("timeout waiting for %s", what)
		}
		time.Sleep(time.Millisecond)
	}
}

// expectedSet returns the chunks within radius r of (x,z) (nearest-point
// distance), as the streamer computes them.
func expectedSet(x, z, r, size float64) map[world.ChunkCoord]bool {
	m := map[world.ChunkCoord]bool{}
	c0, c1 := world.ChunkOf(x-r, z-r), world.ChunkOf(x+r, z+r)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			c := world.ChunkCoord{X: cx, Z: cz}
			if chunkDist(c, x, z) <= r && c.InBounds(size) {
				m[c] = true
			}
		}
	}
	return m
}

func TestNearestFirstAndComplete(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 1}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(10, 20, 300, 64)
	want := expectedSet(10, 20, 300, 0)
	waitFor(t, "all chunks", func() bool { return s.Stats().Generated == int64(len(want)) && s.Idle() })
	cl := newClient()
	cl.drain(t, out)
	if len(cl.chunks) != len(want) {
		t.Fatalf("client has %d chunks, want %d", len(cl.chunks), len(want))
	}
	for c := range want {
		if _, ok := cl.chunks[c]; !ok {
			t.Fatalf("missing chunk %v", c)
		}
	}
	// One worker: generation order is non-decreasing in distance.
	prev := -1.0
	for _, k := range fg.order {
		d := chunkDist(k.Coord, 10, 20)
		if d < prev {
			t.Fatalf("chunk %v (d=%.1f) generated after d=%.1f", k.Coord, d, prev)
		}
		prev = d
	}
	// LOD rings and detail flag.
	for c, k := range cl.chunks {
		d := chunkDist(c, 10, 20)
		wantLOD := uint8(3)
		for i, lim := range [3]float64{192, 384, 768} {
			if d <= lim {
				wantLOD = uint8(i)
				break
			}
		}
		if k.LOD != wantLOD || k.Detail != (d <= 64) {
			t.Fatalf("chunk %v d=%.1f got lod %d detail %v", c, d, k.LOD, k.Detail)
		}
	}
	if st := s.Stats(); st.GenMaxMs < st.GenP50Ms || st.Loaded != len(want) {
		t.Fatalf("stats inconsistent: %+v", st)
	}
}

func TestReprioritiseOnMove(t *testing.T) {
	fg := &fakeGen{gate: make(chan struct{}), started: make(chan Key, 1)}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 1}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 640, 0)
	first := <-fg.started // worker holds the nearest job
	if chunkDist(first.Coord, 0, 0) != 0 {
		t.Fatalf("first job %v not at viewer", first.Coord)
	}
	// Move within the load area; the queue must be reordered around the
	// new position (the running job finishes, the next one is nearest the
	// new viewer).
	s.SetViewer(400, 400, 640, 0)
	fg.gate <- struct{}{}
	next := <-fg.started
	if d := chunkDist(next.Coord, 400, 400); d != 0 {
		t.Fatalf("after moving, next job %v at distance %.1f, want 0", next.Coord, d)
	}
	close(fg.gate)
	go func() {
		for range fg.started {
		}
	}()
	waitFor(t, "idle", s.Idle)
}

func TestCancelObsoleteAndDrop(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 3}, fg.gen, dropFrame, out)
	defer s.Close()
	cl := newClient()
	s.SetViewer(0, 0, 200, 0)
	waitFor(t, "first set", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	cl.drain(t, out)
	first := len(cl.chunks)

	// Gate generation, move far away: pending jobs for the new area queue up;
	// moving again cancels them (running ones via ctx).
	fg.gate = make(chan struct{})
	s.SetViewer(5000, 0, 200, 0)
	waitFor(t, "jobs running", func() bool { return s.Stats().Running > 0 })
	s.SetViewer(-5000, 0, 200, 0)
	// Open the gate only after a running job has seen its context cancelled:
	// otherwise a job's select may pick the closed gate over ctx.Done.
	waitFor(t, "running jobs cancelled", func() bool {
		fg.mu.Lock()
		defer fg.mu.Unlock()
		return fg.ctxErrs > 0
	})
	close(fg.gate)
	waitFor(t, "idle", s.Idle)
	cl.drain(t, out)
	if cl.drops != first {
		t.Fatalf("drops %d, want %d (all chunks of the first area)", cl.drops, first)
	}
	want := expectedSet(-5000, 0, 200, 0)
	if len(cl.chunks) != len(want) {
		t.Fatalf("client holds %d chunks, want %d", len(cl.chunks), len(want))
	}
	for c := range cl.chunks {
		if !want[c] {
			t.Fatalf("stale chunk %v delivered", c)
		}
	}
	st := s.Stats()
	if st.Cancelled == 0 {
		t.Fatal("no jobs cancelled")
	}
	fg.mu.Lock()
	errs := fg.ctxErrs
	fg.mu.Unlock()
	if errs == 0 {
		t.Fatal("running jobs were not cancelled through their context")
	}
}

func TestBackpressure(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(4)
	const workers = 2
	s := New(Config{Workers: workers}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 600, 0)
	want := expectedSet(0, 0, 600, 0)
	// Without a consumer, generation stalls: at most 4 queued + one finished
	// frame per worker waiting for a reservation.
	waitFor(t, "stall", func() bool {
		_, b := out.Depth()
		return b == 4
	})
	time.Sleep(50 * time.Millisecond)
	fg.mu.Lock()
	n := len(fg.order)
	fg.mu.Unlock()
	if n > 4+workers {
		t.Fatalf("generated %d frames with outbox bound 4 and %d workers", n, workers)
	}
	if _, b := out.Depth(); b > 4 {
		t.Fatalf("bulk depth %d exceeds bound", b)
	}
	// Consuming lets it finish.
	cl := newClient()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	for len(cl.chunks) < len(want) {
		f, err := out.Next(ctx)
		if err != nil {
			t.Fatal(err)
		}
		cl.apply(t, f)
	}
}

func TestHysteresisNoChurn(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 2, Hysteresis: 32}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 300, 50)
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	base := s.Stats()
	// Jitter by up to 15 m around the position (30 m span < 32 m hysteresis).
	for i := 0; i < 200; i++ {
		d := 15 * math.Sin(float64(i))
		s.SetViewer(d, 0, 300, 50)
	}
	s.SetViewer(0, 0, 300, 50)
	waitFor(t, "idle", s.Idle)
	st := s.Stats()
	if st.Dropped != base.Dropped {
		t.Fatalf("jitter caused %d drops", st.Dropped-base.Dropped)
	}
	// Some chunks may need regeneration only if they crossed a ring by more
	// than the hysteresis; with a 30 m span < 32 m hysteresis there are none
	// except chunks newly entering the radius.
	cl := newClient()
	cl.drain(t, out)
	if int(st.Generated) > len(cl.chunks)+40 {
		t.Fatalf("jitter caused churn: generated %d for %d chunks", st.Generated, len(cl.chunks))
	}
}

func TestInvalidateRegenerates(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 2}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 100, 0)
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	g0 := s.Stats().Generated
	s.Invalidate([]world.ChunkCoord{{X: 0, Z: 0}, {X: 999, Z: 999}})
	waitFor(t, "regen", func() bool { return s.Idle() && s.Stats().Generated == g0+1 })
	fg.mu.Lock()
	last := fg.order[len(fg.order)-1]
	fg.mu.Unlock()
	if last.Coord != (world.ChunkCoord{}) {
		t.Fatalf("regenerated %v", last.Coord)
	}
}

// TestInvalidateWhilePending is a regression test: a chunk invalidated
// while its regeneration was still queued must not be dropped by the
// refresh that a second invalidation (of another chunk) triggers.
func TestInvalidateWhilePending(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 1}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(32, 32, 100, 0)
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	g0 := s.Stats().Generated
	fg.mu.Lock()
	fg.gate = make(chan struct{}) // the single worker blocks on the next job
	fg.mu.Unlock()
	a, b, c := world.ChunkCoord{X: 0, Z: 0}, world.ChunkCoord{X: 1, Z: 0}, world.ChunkCoord{X: 0, Z: 1}
	s.Invalidate([]world.ChunkCoord{a}) // runs (blocked at the gate)
	waitFor(t, "running", func() bool { return s.Stats().Running == 1 })
	s.Invalidate([]world.ChunkCoord{b}) // queued
	s.Invalidate([]world.ChunkCoord{c}) // queued; its refresh must keep b
	for i := range 3 {
		select {
		case fg.gate <- struct{}{}:
		case <-time.After(10 * time.Second):
			t.Fatalf("only %d of 3 regenerations ran (a queued job was dropped)", i)
		}
	}
	waitFor(t, "regen", func() bool { return s.Idle() && s.Stats().Generated == g0+3 })
	fg.mu.Lock()
	defer fg.mu.Unlock()
	got := map[world.ChunkCoord]bool{}
	for _, k := range fg.order[len(fg.order)-3:] {
		got[k.Coord] = true
	}
	if !got[a] || !got[b] || !got[c] {
		t.Fatalf("regenerated %v, want %v %v %v", fg.order[len(fg.order)-3:], a, b, c)
	}
}

// TestPartialUpdatesCoalesce: section changes of a chunk the client holds
// regenerate only those sections; changes arriving while the update is
// queued merge into it, a running update that is restarted keeps its
// sections, a full invalidation stays full, and an update with nothing to
// send pushes no frame.
func TestPartialUpdatesCoalesce(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 1}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(32, 32, 100, 0)
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	g0 := s.Stats().Generated
	fg.mu.Lock()
	fg.gate = make(chan struct{})
	n0 := len(fg.order)
	fg.mu.Unlock()
	a, b, c := world.ChunkCoord{X: 0, Z: 0}, world.ChunkCoord{X: 1, Z: 0}, world.ChunkCoord{X: 0, Z: 1}
	s.InvalidateSections([]world.ChunkCoord{a}, SectionsOf(5))
	waitFor(t, "running", func() bool { return s.Stats().Running == 1 })
	s.InvalidateSections([]world.ChunkCoord{b}, SectionsOf(3))
	s.InvalidateChanges([]Change{{b, SectionsOf(7)}, {a, SectionsOf(4)}}) // b merges, a restarts
	s.Invalidate([]world.ChunkCoord{c})
	for i := range 3 {
		select {
		case fg.gate <- struct{}{}:
		case <-time.After(10 * time.Second):
			t.Fatalf("only %d of 3 updates ran", i)
		}
	}
	waitFor(t, "updates", func() bool { return s.Idle() && s.Stats().Generated == g0+3 })
	fg.mu.Lock()
	got := map[world.ChunkCoord]Sections{}
	for i, k := range fg.order[n0:] {
		got[k.Coord] = fg.secs[n0+i] // the last run wins (the restarted a)
	}
	fg.gate = nil
	fg.nothing = SectionsOf(9)
	fg.mu.Unlock()
	want := map[world.ChunkCoord]Sections{a: SectionsOf(4, 5), b: SectionsOf(3, 7), c: Full}
	for k, w := range want {
		if got[k] != w {
			t.Errorf("chunk %v regenerated sections %b, want %b", k, got[k], w)
		}
	}
	cl := newClient()
	cl.drain(t, out)
	s.InvalidateSections([]world.ChunkCoord{a}, SectionsOf(9))
	waitFor(t, "empty update", func() bool {
		fg.mu.Lock()
		defer fg.mu.Unlock()
		return s.Idle() && fg.secs[len(fg.secs)-1] == SectionsOf(9)
	})
	if g := s.Stats().Generated; g != g0+3 {
		t.Fatalf("an update with nothing to send counted as generated (%d)", g-g0)
	}
	if f, ok := out.TryNext(); ok {
		t.Fatalf("an update with nothing to send pushed %d bytes", len(f))
	}
	// The chunk is still up to date: a later change is an update again.
	s.InvalidateSections([]world.ChunkCoord{a}, SectionsOf(2))
	waitFor(t, "update", func() bool { return s.Idle() && s.Stats().Generated == g0+4 })
}

func TestWorldBounds(t *testing.T) {
	fg := &fakeGen{}
	out := NewOutbox(1 << 12)
	s := New(Config{Workers: 2, WorldSize: 256}, fg.gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(0, 0, 1000, 0)
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Generated > 0 })
	if n := len(s.Loaded()); n != 16 {
		t.Fatalf("256 m world should stream 4x4 chunks, got %d", n)
	}
}

func TestFailedGenerationNotRetriedEndlessly(t *testing.T) {
	var calls int
	var mu sync.Mutex
	gen := func(ctx context.Context, k Key, _ Sections, buf []byte) ([]byte, error) {
		mu.Lock()
		calls++
		mu.Unlock()
		return buf, context.DeadlineExceeded // any error
	}
	out := NewOutbox(8)
	s := New(Config{Workers: 1}, gen, dropFrame, out)
	defer s.Close()
	s.SetViewer(32, 32, 10, 0) // one chunk; key stable while moving inside it
	waitFor(t, "idle", func() bool { return s.Idle() && s.Stats().Failed > 0 })
	for i := 0; i < 50; i++ {
		s.SetViewer(32+0.1*float64(i), 32, 10, 0)
	}
	waitFor(t, "idle", s.Idle)
	mu.Lock()
	defer mu.Unlock()
	if calls != 1 {
		t.Fatalf("failed chunks retried %d times", calls)
	}
}

func TestNoGoroutineLeak(t *testing.T) {
	before := runtime.NumGoroutine()
	for i := 0; i < 3; i++ {
		fg := &fakeGen{gate: make(chan struct{})}
		out := NewOutbox(2)
		s := New(Config{Workers: 4}, fg.gen, dropFrame, out)
		s.SetViewer(0, 0, 500, 0)
		waitFor(t, "running", func() bool { return s.Stats().Running == 4 })
		// Workers are blocked inside generation and (after the gate opens)
		// on reservations; Close must still stop all of them.
		go func() { time.Sleep(10 * time.Millisecond); close(fg.gate) }()
		s.Close()
		out.Close()
	}
	deadline := time.Now().Add(5 * time.Second)
	for runtime.NumGoroutine() > before {
		if time.Now().After(deadline) {
			buf := make([]byte, 1<<16)
			n := runtime.Stack(buf, true)
			t.Fatalf("goroutines leaked: %d > %d\n%s", runtime.NumGoroutine(), before, buf[:n])
		}
		time.Sleep(5 * time.Millisecond)
	}
}

func TestOutboxOrderingAndClose(t *testing.T) {
	o := NewOutbox(1)
	ctx := context.Background()
	if err := o.Reserve(ctx); err != nil {
		t.Fatal(err)
	}
	o.PushReserved([]byte("data1"))
	o.PushDrop([]byte("drop1"))
	o.PushControl([]byte("ctrl"))
	tctx, cancel := context.WithTimeout(ctx, 20*time.Millisecond)
	if err := o.Reserve(tctx); err == nil {
		t.Fatal("reserve beyond bound succeeded")
	}
	cancel()
	if o.PeekLen() != 4 {
		t.Fatalf("peek %d", o.PeekLen())
	}
	for _, want := range []string{"ctrl", "data1", "drop1"} {
		f, err := o.Next(ctx)
		if err != nil || string(f) != want {
			t.Fatalf("got %q %v want %q", f, err, want)
		}
	}
	if err := o.Reserve(ctx); err != nil {
		t.Fatal("slot not freed by consumption")
	}
	o.Unreserve()
	done := make(chan error)
	go func() { _, err := o.Next(ctx); done <- err }()
	o.Close()
	if err := <-done; err != ErrClosed {
		t.Fatalf("Next after close: %v", err)
	}
	if f, b := o.Sent(); f != 3 || b != 14 {
		t.Fatalf("sent %d frames %d bytes", f, b)
	}
}

// TestPushControlAfterFencesChunkFrames: a control frame about chunk A is
// delivered after every frame of A queued before it (and after earlier
// fenced frames of A), but still before later frames and ahead of the
// frames of other chunks queued after A's last one; without a queued frame
// of A it takes the control lane.
func TestPushControlAfterFencesChunkFrames(t *testing.T) {
	o := NewOutbox(8)
	ctx := context.Background()
	a, b := world.ChunkCoord{X: 1}, world.ChunkCoord{X: 2}
	data := func(s string, c world.ChunkCoord) {
		if err := o.Reserve(ctx); err != nil {
			t.Fatal(err)
		}
		o.PushReservedFor([]byte(s), c)
	}
	o.PushControlAfter([]byte("su0"), []world.ChunkCoord{a}) // nothing of A queued: control lane
	data("a1", a)
	data("b1", b)
	o.PushDropFor([]byte("dropB"), b)
	o.PushControlAfter([]byte("su1"), []world.ChunkCoord{a})
	o.PushControlAfter([]byte("su2"), []world.ChunkCoord{a})
	data("a2", a)
	o.PushControl([]byte("ctl"))
	var got []string
	for {
		f, ok := o.TryNext()
		if !ok {
			break
		}
		got = append(got, string(f))
	}
	want := []string{"su0", "ctl", "a1", "su1", "su2", "b1", "dropB", "a2"}
	if !slices.Equal(got, want) {
		t.Fatalf("order %v, want %v", got, want)
	}
	if _, bulk := o.Depth(); bulk != 0 {
		t.Fatal("frames left")
	}
	for range 8 { // all reservations returned
		if err := o.Reserve(ctx); err != nil {
			t.Fatal(err)
		}
	}
}

// TestPushControlBarrierFollowsEverythingQueued: a barrier (SaveResult,
// Bye) is delivered after every frame queued before it in either lane -
// control frames, chunk data, drops and StructuralUpdates fenced into the
// bulk lane - while frames queued after it may overtake it; with an empty
// bulk lane it is an ordinary control frame.
func TestPushControlBarrierFollowsEverythingQueued(t *testing.T) {
	o := NewOutbox(8)
	ctx := context.Background()
	a, b := world.ChunkCoord{X: 1}, world.ChunkCoord{X: 2}
	data := func(s string, c world.ChunkCoord) {
		if err := o.Reserve(ctx); err != nil {
			t.Fatal(err)
		}
		o.PushReservedFor([]byte(s), c)
	}
	o.PushControlBarrier([]byte("save0")) // nothing queued: control lane
	o.PushControl([]byte("env0"))
	data("a1", a)
	o.PushControlAfter([]byte("su1"), []world.ChunkCoord{a})
	data("b1", b)
	o.PushDropFor([]byte("dropB"), b)
	o.PushControl([]byte("stats"))
	o.PushControlBarrier([]byte("save1"))
	o.PushControl([]byte("env1"))                            // later control frame: may overtake
	o.PushControlAfter([]byte("su2"), []world.ChunkCoord{a}) // later, fenced behind a1: may overtake
	data("a2", a)
	o.PushControlBarrier([]byte("bye"))
	var got []string
	for {
		f, ok := o.TryNext()
		if !ok {
			break
		}
		got = append(got, string(f))
	}
	want := []string{"save0", "env0", "stats", "env1", "a1", "su1", "su2", "b1", "dropB", "save1", "a2", "bye"}
	if !slices.Equal(got, want) {
		t.Fatalf("order %v, want %v", got, want)
	}
	pos := func(s string) int { return slices.Index(got, s) }
	for _, before := range []string{"env0", "a1", "su1", "b1", "dropB", "stats"} {
		if pos(before) > pos("save1") {
			t.Errorf("%s queued before save1 but delivered after it", before)
		}
	}
	for range 8 { // all reservations returned
		if err := o.Reserve(ctx); err != nil {
			t.Fatal(err)
		}
	}
}

// TestPurgeBulkKeepsFencedControlFrames: a world switch or shutdown
// discards queued chunk data and drops (returning their reservations) but
// keeps StructuralUpdates and barriers fenced into the bulk lane, in order,
// behind the control frames already queued.
func TestPurgeBulkKeepsFencedControlFrames(t *testing.T) {
	o := NewOutbox(4)
	ctx := context.Background()
	a := world.ChunkCoord{X: 1}
	for _, s := range []string{"a1", "a2"} {
		if err := o.Reserve(ctx); err != nil {
			t.Fatal(err)
		}
		o.PushReservedFor([]byte(s), a)
	}
	o.PushControlAfter([]byte("su1"), []world.ChunkCoord{a})
	o.PushDrop([]byte("drop"))
	o.PushControlBarrier([]byte("bye"))
	o.PushControl([]byte("ctl"))
	o.PurgeBulk()
	var got []string
	for {
		f, ok := o.TryNext()
		if !ok {
			break
		}
		got = append(got, string(f))
	}
	if want := []string{"ctl", "su1", "bye"}; !slices.Equal(got, want) {
		t.Fatalf("after purge %v, want %v", got, want)
	}
	for range 4 {
		if err := o.Reserve(ctx); err != nil {
			t.Fatal("reservation of a purged frame not returned")
		}
	}
}

// BenchmarkStreamerThroughput measures scheduling overhead with a trivial
// generator: chunks/s the pool can push through a consumed outbox.
func BenchmarkStreamerThroughput(b *testing.B) {
	fg := &fakeGen{}
	out := NewOutbox(64)
	s := New(Config{}, fg.gen, dropFrame, out)
	defer s.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() {
		for {
			f, err := out.Next(ctx)
			if err != nil {
				return
			}
			out.Recycle(f)
		}
	}()
	b.ReportAllocs()
	b.ResetTimer()
	total := 0
	for i := 0; i < b.N; i++ {
		x := float64(i%2) * 100000
		s.SetViewer(x, 0, 512, 0)
		total += len(expectedSet(x, 0, 512, 0))
		for !s.Idle() {
			time.Sleep(50 * time.Microsecond)
		}
	}
	b.ReportMetric(float64(total)/b.Elapsed().Seconds(), "chunks/s")
}
