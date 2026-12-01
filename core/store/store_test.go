package store

import (
	"bytes"
	"errors"
	"math"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sync"
	"testing"

	"ultrareal/core/world"
)

// backends opens the same logical store on disk and in memory; both must
// behave identically.
var backends = []struct {
	name string
	open func(t *testing.T) (s *Store, reopen func() *Store)
}{
	{"disk", func(t *testing.T) (*Store, func() *Store) {
		dir := t.TempDir()
		s := mustOpen(t, dir, Options{})
		return s, func() *Store { return mustOpen(t, dir, Options{}) }
	}},
	{"memfs", func(t *testing.T) (*Store, func() *Store) {
		fs := newMemFS()
		s := mustOpen(t, "", memOpts(fs))
		return s, func() *Store { return mustOpen(t, "", memOpts(fs)) }
	}},
}

func TestRecordSemantics(t *testing.T) {
	a, b := world.ChunkCoord{X: 1, Z: -2}, world.ChunkCoord{X: -7, Z: 3}
	type step struct {
		do     func(s *Store) error
		commit bool
	}
	put := func(c world.ChunkCoord, k Kind, v string) step {
		return step{do: func(s *Store) error { return s.Put(c, k, []byte(v)) }}
	}
	del := func(c world.ChunkCoord, k Kind) step {
		return step{do: func(s *Store) error { return s.Delete(c, k) }}
	}
	delChunk := func(c world.ChunkCoord) step { return step{do: func(s *Store) error { return s.DeleteChunk(c) }} }
	commit := step{commit: true}
	reset := step{do: func(s *Store) error { return s.ResetWorld() }}
	tests := []struct {
		name  string
		steps []step
		want  map[recKey]string
	}{
		{"put get", []step{put(a, 1, "x")}, map[recKey]string{{a, 1}: "x"}},
		{"overwrite pending", []step{put(a, 1, "x"), put(a, 1, "y")}, map[recKey]string{{a, 1}: "y"}},
		{"overwrite committed", []step{put(a, 1, "x"), commit, put(a, 1, "y")}, map[recKey]string{{a, 1}: "y"}},
		{"delete pending put", []step{put(a, 1, "x"), del(a, 1)}, map[recKey]string{}},
		{"delete committed", []step{put(a, 1, "x"), put(a, 2, "z"), commit, del(a, 1)}, map[recKey]string{{a, 2}: "z"}},
		{"delete then put", []step{put(a, 1, "x"), commit, del(a, 1), put(a, 1, "w")}, map[recKey]string{{a, 1}: "w"}},
		{"delete chunk", []step{put(a, 1, "x"), put(a, 2, "y"), put(b, 1, "q"), commit, delChunk(a)}, map[recKey]string{{b, 1}: "q"}},
		{"delete chunk then put", []step{put(a, 1, "x"), put(a, 2, "y"), commit, delChunk(a), put(a, 3, "n")}, map[recKey]string{{a, 3}: "n"}},
		{"put then delete chunk", []step{put(a, 1, "x"), commit, put(a, 2, "y"), delChunk(a)}, map[recKey]string{}},
		{"reset", []step{put(a, 1, "x"), put(b, 2, "y"), commit, reset}, map[recKey]string{}},
		{"reset then put", []step{put(a, 1, "x"), commit, reset, put(b, 2, "y")}, map[recKey]string{{b, 2}: "y"}},
		{"empty payload", []step{put(a, 1, "")}, map[recKey]string{{a, 1}: ""}},
	}
	for _, be := range backends {
		for _, tc := range tests {
			t.Run(be.name+"/"+tc.name, func(t *testing.T) {
				s, reopen := be.open(t)
				m := newModel()
				for k, v := range tc.want {
					m.recs[k] = []byte(v)
				}
				for _, st := range tc.steps {
					if st.commit {
						mustCommit(t, s)
					} else if err := st.do(s); err != nil {
						t.Fatal(err)
					}
				}
				requireMatch(t, s, m) // pending view
				mustCommit(t, s)
				requireMatch(t, s, m) // committed view
				if err := s.Close(); err != nil {
					t.Fatal(err)
				}
				s = reopen()
				defer s.Close()
				requireMatch(t, s, m) // durable view
			})
		}
	}
}

func TestRandomizedAgainstModel(t *testing.T) {
	for _, be := range backends {
		t.Run(be.name, func(t *testing.T) {
			rng := rand.New(rand.NewPCG(1, 2))
			s, reopen := be.open(t)
			s.opts.RollSize = 64 << 10 // exercise sealing and many files
			m := newModel()
			for round := range 60 {
				randomChanges(t, rng, s, m, 1+rng.IntN(80), 40)
				requireMatch(t, s, m)
				mustCommit(t, s)
				switch round % 10 {
				case 3:
					if _, err := s.compact(true); err != nil {
						t.Fatal(err)
					}
				case 7:
					s.Close()
					s = reopen()
					s.opts.RollSize = 64 << 10
				}
				requireMatch(t, s, m)
			}
			s.Close()
			s = reopen()
			defer s.Close()
			requireMatch(t, s, m)
			if r := s.Recovery(); r.TornTailBytes != 0 || r.FallbackScans != 0 || len(r.CorruptRecords) != 0 {
				t.Fatalf("clean reopen reported recovery: %+v", r)
			}
		})
	}
}

func TestMetaAndReset(t *testing.T) {
	s := OpenMemory()
	defer s.Close()
	c := world.ChunkCoord{X: 4, Z: 4}
	must(t, s.PutMeta("config", []byte(`{"seed":"42"}`)))
	must(t, s.PutMeta("sim_time", []byte{1}))
	must(t, s.Put(c, KindTerrain, []byte("edit")))
	must(t, s.AppendEvent(1, []byte("boom")))
	mustCommit(t, s)
	must(t, s.DeleteMeta("sim_time"))
	must(t, s.ResetWorld())
	mustCommit(t, s)
	if _, ok, _ := s.Get(c, KindTerrain); ok {
		t.Fatal("record survived ResetWorld")
	}
	if v, ok, _ := s.GetMeta("config"); !ok || string(v) != `{"seed":"42"}` {
		t.Fatal("config meta lost by ResetWorld")
	}
	if _, ok, _ := s.GetMeta("sim_time"); ok {
		t.Fatal("deleted meta still present")
	}
	for range s.Events(math.Inf(-1), math.Inf(1)) {
		t.Fatal("events survived ResetWorld")
	}
	if s.Len() != 0 {
		t.Fatal("chunks survived reset")
	}
	// Events can start again from any time after a reset.
	must(t, s.AppendEvent(0, nil))
	if err := s.AppendEvent(-1, nil); !errors.Is(err, ErrEventOrder) {
		t.Fatalf("out-of-order event: %v", err)
	}
	if err := s.PutMeta("", nil); !errors.Is(err, ErrInvalidMetaKV) {
		t.Fatalf("empty meta key: %v", err)
	}
}

func TestEventRanges(t *testing.T) {
	for _, be := range backends {
		t.Run(be.name, func(t *testing.T) {
			s, reopen := be.open(t)
			s.opts.RollSize = 4 << 10 // several event files
			var all []Event
			for i := range 500 {
				e := Event{SimTime: float64(i) * 0.5, Payload: []byte{byte(i), byte(i >> 8)}}
				must(t, s.AppendEvent(e.SimTime, e.Payload))
				all = append(all, e)
				if i%37 == 0 {
					mustCommit(t, s)
				}
			}
			check := func(s *Store) {
				t.Helper()
				for _, r := range [][2]float64{{0, 1}, {10, 20.25}, {100, 1e9}, {-5, 0}, {math.Inf(-1), math.Inf(1)}} {
					var got []Event
					for e, err := range s.Events(r[0], r[1]) {
						must(t, err)
						got = append(got, e)
					}
					var want []Event
					for _, e := range all {
						if e.SimTime >= r[0] && e.SimTime < r[1] {
							want = append(want, e)
						}
					}
					if len(got) != len(want) {
						t.Fatalf("range %v: %d events, want %d", r, len(got), len(want))
					}
					for i := range got {
						if got[i].SimTime != want[i].SimTime || !bytes.Equal(got[i].Payload, want[i].Payload) {
							t.Fatalf("range %v: event %d differs", r, i)
						}
					}
				}
			}
			check(s) // includes pending events
			mustCommit(t, s)
			s.Close()
			s = reopen()
			defer s.Close()
			check(s)
			if err := s.AppendEvent(1, nil); !errors.Is(err, ErrEventOrder) {
				t.Fatalf("event before committed log end: %v", err)
			}
		})
	}
}

// TestIncrementalCommitCost checks that a commit writes bytes proportional
// to the change, independent of how large the world is.
func TestIncrementalCommitCost(t *testing.T) {
	written := map[int]int64{}
	for _, n := range []int{100, 5000} {
		s := OpenMemory()
		rng := rand.New(rand.NewPCG(3, 4))
		for i := range n {
			must(t, s.Put(world.ChunkCoord{X: int32(i), Z: 0}, KindProps, payload(rng, 300)))
		}
		mustCommit(t, s)
		must(t, s.Put(world.ChunkCoord{X: 1, Z: 0}, KindProps, payload(rng, 300)))
		must(t, s.PutMeta("config", make([]byte, 200)))
		st := mustCommit(t, s)
		written[n] = st.BytesWritten
		if st.Records != 1 || st.Syncs != 1 {
			t.Fatalf("n=%d: records=%d syncs=%d", n, st.Records, st.Syncs)
		}
		s.Close()
	}
	if d := written[100] - written[5000]; d < -64 || d > 64 || written[5000] > 1024 {
		t.Fatalf("single-record commit wrote %v bytes (world 100 vs 5000 chunks)", written)
	}
}

func TestCompressionPolicy(t *testing.T) {
	rng := rand.New(rand.NewPCG(5, 6))
	random := make([]byte, 4000)
	for i := range random {
		random[i] = byte(rng.Uint32())
	}
	c := world.ChunkCoord{}
	tests := []struct {
		name      string
		opts      Options
		data      []byte
		wantCodec uint8
	}{
		{"compressible", Options{}, bytes.Repeat([]byte("terrain-edit "), 300), codecZstd},
		{"incompressible", Options{}, random, codecRaw},
		{"below threshold", Options{}, bytes.Repeat([]byte{1}, DefaultCompressMinSize-1), codecRaw},
		{"disabled", Options{Compression: CompressNone}, bytes.Repeat([]byte("x"), 5000), codecRaw},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			fs := newMemFS()
			opts := tc.opts
			opts.fs, opts.noLock = fs, true
			s := mustOpen(t, "", opts)
			defer s.Close()
			must(t, s.Put(c, KindMisc, tc.data))
			mustCommit(t, s)
			l, _ := s.cur.index.lookup(c, KindMisc)
			if l.codec != tc.wantCodec {
				t.Fatalf("codec %d, want %d (raw %d stored %d)", l.codec, tc.wantCodec, l.raw, l.size)
			}
			got, ok, err := s.Get(c, KindMisc)
			if err != nil || !ok || !bytes.Equal(got, tc.data) {
				t.Fatalf("round trip failed: %v %v", ok, err)
			}
		})
	}
}

func TestConcurrentReadersAndWriter(t *testing.T) {
	s := mustOpen(t, t.TempDir(), Options{RollSize: 32 << 10})
	defer s.Close()
	const n = 64
	val := func(i, gen int) []byte { return []byte{byte(i), byte(gen), 7, 7, 7} }
	for i := range n {
		must(t, s.Put(world.ChunkCoord{X: int32(i)}, KindDebris, val(i, 0)))
	}
	mustCommit(t, s)
	var wg sync.WaitGroup
	done := make(chan struct{})
	errs := make(chan error, 8)
	for r := range 4 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			rng := rand.New(rand.NewPCG(uint64(r), 9))
			for {
				select {
				case <-done:
					return
				default:
				}
				i := rng.IntN(n)
				d, ok, err := s.Get(world.ChunkCoord{X: int32(i)}, KindDebris)
				if err != nil || !ok || d[0] != byte(i) {
					errs <- errors.New("bad concurrent read")
					return
				}
				for range s.Chunks() {
				}
				_ = s.Kinds(world.ChunkCoord{X: int32(i)})
			}
		}()
	}
	for gen := 1; gen < 40; gen++ {
		for i := range n {
			must(t, s.Put(world.ChunkCoord{X: int32(i)}, KindDebris, val(i, gen)))
		}
		mustCommit(t, s)
		if gen%10 == 0 {
			if _, err := s.compact(true); err != nil {
				t.Fatal(err)
			}
			must(t, s.Snapshot("s"))
		}
	}
	close(done)
	wg.Wait()
	select {
	case err := <-errs:
		t.Fatal(err)
	default:
	}
}

func TestClosedStore(t *testing.T) {
	s := OpenMemory()
	must(t, s.Close())
	must(t, s.Close()) // idempotent
	if err := s.Put(world.ChunkCoord{}, 1, nil); !errors.Is(err, ErrClosed) {
		t.Fatal(err)
	}
	if _, _, err := s.Get(world.ChunkCoord{}, 1); !errors.Is(err, ErrClosed) {
		t.Fatal(err)
	}
	if _, err := s.Commit(); !errors.Is(err, ErrClosed) {
		t.Fatal(err)
	}
}

func TestUncommittedChangesDiscardedOnClose(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{})
	must(t, s.Put(world.ChunkCoord{}, 1, []byte("kept")))
	mustCommit(t, s)
	must(t, s.Put(world.ChunkCoord{}, 1, []byte("lost")))
	must(t, s.Close())
	s = mustOpen(t, dir, Options{})
	defer s.Close()
	if d, _, _ := s.Get(world.ChunkCoord{}, 1); string(d) != "kept" {
		t.Fatalf("got %q", d)
	}
}

func TestDirectoryLayout(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{})
	must(t, s.Put(world.ChunkCoord{}, 1, []byte("x")))
	must(t, s.AppendEvent(1, []byte("e")))
	mustCommit(t, s)
	must(t, s.Snapshot("first"))
	if s.CacheDir() != filepath.Join(dir, "cache") {
		t.Fatalf("cache dir %q", s.CacheDir())
	}
	for _, p := range []string{"LOCK", "cache", "save/data/0000000002.dat", "save/events/0000000001.evl", "save/snapshots/6669727374.snap"} {
		if _, err := os.Stat(filepath.Join(dir, p)); err != nil {
			t.Errorf("missing %s: %v", p, err)
		}
	}
	must(t, os.WriteFile(filepath.Join(s.CacheDir(), "chunk.bin"), []byte("regenerable"), 0o644))
	must(t, s.Close())
	// The cache is regenerable: deleting it loses nothing.
	must(t, os.RemoveAll(filepath.Join(dir, "cache")))
	s = mustOpen(t, dir, Options{})
	defer s.Close()
	if d, ok, _ := s.Get(world.ChunkCoord{}, 1); !ok || string(d) != "x" {
		t.Fatal("data lost after deleting cache")
	}
	if OpenMemory().CacheDir() != "" {
		t.Fatal("memory store has a cache dir")
	}
}

func TestSingleWriterLock(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{})
	if _, err := Open(dir, Options{}); !errors.Is(err, ErrLocked) {
		t.Fatalf("second open in-process: %v, want ErrLocked", err)
	}
	// Another process must be refused too.
	cmd := exec.Command(os.Args[0], "-test.run=^TestLockHelperProcess$")
	cmd.Env = append(os.Environ(), "STORE_LOCK_DIR="+dir)
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("helper: %v\n%s", err, out)
	}
	if !bytes.Contains(out, []byte("LOCKED")) {
		t.Fatalf("other process could open a locked save:\n%s", out)
	}
	must(t, s.Close())
	s2 := mustOpen(t, dir, Options{})
	must(t, s2.Close())
}

// TestLockHelperProcess runs in a child process for TestSingleWriterLock.
func TestLockHelperProcess(t *testing.T) {
	dir := os.Getenv("STORE_LOCK_DIR")
	if dir == "" {
		t.Skip("helper process only")
	}
	s, err := Open(dir, Options{})
	if errors.Is(err, ErrLocked) {
		os.Stdout.WriteString("LOCKED\n")
		return
	}
	if err == nil {
		s.Close()
	}
	os.Stdout.WriteString("OPENED\n")
}

func TestSnapshotNames(t *testing.T) {
	s := OpenMemory()
	defer s.Close()
	for _, bad := range []string{"", string(make([]byte, maxSnapName+1)), "a\x00b"} {
		if err := s.Snapshot(bad); !errors.Is(err, ErrInvalidName) {
			t.Errorf("Snapshot(%q): %v", bad, err)
		}
	}
	// Names that differ only by case or contain path characters are distinct and safe.
	for _, ok := range []string{"Autosave", "autosave", "../x", "con", "día 3"} {
		must(t, s.Snapshot(ok))
	}
	got := []string{}
	for _, si := range s.Snapshots() {
		got = append(got, si.Name)
	}
	slices.Sort(got)
	if len(got) != 5 {
		t.Fatalf("snapshots %v", got)
	}
}

func must(t testing.TB, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}
