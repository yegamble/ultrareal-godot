package store

import (
	"errors"
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"testing"

	"ultrareal/core/world"
)

// crashOp is an operation that may be interrupted by a simulated crash. It
// returns the model of the state it commits.
type crashOp struct {
	name string
	run  func(t *testing.T, s *Store, a *model, snap *model, rng *rand.Rand) (*model, error)
}

var crashOps = []crashOp{
	{"commit", func(t *testing.T, s *Store, a, _ *model, rng *rand.Rand) (*model, error) {
		b := a.clone()
		randomChanges(t, rng, s, b, 40, 30)
		_, err := s.Commit()
		return b, err
	}},
	{"commit-seal", func(t *testing.T, s *Store, a, _ *model, rng *rand.Rand) (*model, error) {
		b := a.clone()
		for i := range 12 { // exceeds RollSize: the commit seals the append file
			c := world.ChunkCoord{X: int32(i), Z: 99}
			d := payload(rng, 1500)
			must(t, s.Put(c, KindTerrain, d))
			b.recs[recKey{c, KindTerrain}] = d
		}
		_, err := s.Commit()
		return b, err
	}},
	{"commit-reset", func(t *testing.T, s *Store, a, _ *model, rng *rand.Rand) (*model, error) {
		b := newModel()
		b.meta = a.clone().meta
		must(t, s.ResetWorld())
		randomChanges(t, rng, s, b, 5, 30)
		_, err := s.Commit()
		return b, err
	}},
	{"compact", func(t *testing.T, s *Store, a, _ *model, _ *rand.Rand) (*model, error) {
		_, err := s.compact(true)
		return a, err
	}},
	{"restore", func(t *testing.T, s *Store, _, snap *model, _ *rand.Rand) (*model, error) {
		return snap, s.Restore("base")
	}},
}

// buildBase creates a deterministic multi-commit state with a snapshot.
func buildBase(t *testing.T, s *Store) (cur, snap *model) {
	rng := rand.New(rand.NewPCG(11, 12))
	m := newModel()
	for i := range 4 {
		randomChanges(t, rng, s, m, 60, 30)
		mustCommit(t, s)
		if i == 1 {
			must(t, s.Snapshot("base"))
			snap = m.clone()
		}
	}
	return m, snap
}

// TestCrashAtEveryStep interrupts each operation at every mutating
// file-system call, reverts the file system to what was durable (dropping
// unsynced data and, in the strict mode, unsynced directory entries;
// optionally keeping a torn partial write), reopens, and requires exactly
// the previous state or exactly the new one. Once the operation has
// returned successfully, only the new state is acceptable.
func TestCrashAtEveryStep(t *testing.T) {
	variants := []struct {
		name  string
		eager bool
		torn  bool
	}{{"strict", false, false}, {"eager-names", true, false}, {"torn", false, true}}
	for _, v := range variants {
		for _, op := range crashOps {
			t.Run(v.name+"/"+op.name, func(t *testing.T) {
				sawA, sawB, points := false, false, 0
				for failAt := 1; ; failAt++ {
					points = failAt
					fs := newCrashFS()
					fs.eagerNames = v.eager
					opts := memOpts(fs)
					opts.RollSize = 16 << 10
					s := mustOpen(t, "", opts)
					a, snap := buildBase(t, s)
					if v.torn {
						fs.torn = rand.New(rand.NewPCG(uint64(failAt), 1))
					}
					fs.mu.Lock()
					fs.failOp = fs.ops + failAt
					fs.mu.Unlock()
					b, opErr := op.run(t, s, a, snap, rand.New(rand.NewPCG(21, 22)))
					fs.mu.Lock()
					hit := fs.dead
					fs.mu.Unlock()
					if opErr != nil && !errors.Is(opErr, errInjected) {
						t.Fatalf("failAt %d: unexpected error %v", failAt, opErr)
					}
					fs.crash()
					s2, err := Open("", opts)
					if err != nil {
						t.Fatalf("failAt %d: reopen after crash: %v", failAt, err)
					}
					dA, dB := a.diff(s2), b.diff(s2)
					switch {
					case dB == "":
						sawB = true
					case opErr == nil:
						t.Fatalf("failAt %d: operation succeeded but the crash lost it: %s", failAt, dB)
					case dA == "":
						sawA = true
					default:
						t.Fatalf("failAt %d: state is neither old (%s) nor new (%s)", failAt, dA, dB)
					}
					s2.Close()
					if !hit {
						if failAt == 1 {
							t.Fatal("operation performed no file-system operation")
						}
						break
					}
				}
				t.Logf("%d crash points, sawA=%v sawB=%v", points, sawA, sawB)
				if !sawB {
					t.Fatal("new state never observed")
				}
				if op.name != "compact" && !sawA {
					t.Fatal("old state never observed")
				}
			})
		}
	}
}

// TestCrashDuringRecovery crashes again while Open repairs a torn commit.
func TestCrashDuringRecovery(t *testing.T) {
	for failAt := 1; failAt < 50; failAt++ {
		fs := newCrashFS()
		opts := memOpts(fs)
		opts.RollSize = 16 << 10
		s := mustOpen(t, "", opts)
		a, _ := buildBase(t, s)
		rng := rand.New(rand.NewPCG(1, 1))
		b := a.clone()
		randomChanges(t, rng, s, b, 40, 30)
		fs.mu.Lock()
		fs.failOp = fs.ops + 2 // die after the commit wrote its data, before fsync
		fs.mu.Unlock()
		if _, err := s.Commit(); err == nil {
			t.Fatal("expected injected failure")
		}
		fs.torn = rand.New(rand.NewPCG(uint64(failAt), 2))
		fs.crash()
		fs.mu.Lock()
		fs.failOp = fs.ops + failAt
		fs.mu.Unlock()
		if s2, err := Open("", opts); err == nil {
			s2.Close()
		}
		fs.crash()
		s3 := mustOpen(t, "", opts)
		if d := a.diff(s3); d != "" {
			t.Fatalf("failAt %d: %s", failAt, d)
		}
		// The repaired save keeps working.
		randomChanges(t, rng, s3, a, 10, 30)
		mustCommit(t, s3)
		s3.Close()
		s4 := mustOpen(t, "", opts)
		requireMatch(t, s4, a)
		s4.Close()
	}
}

// diskSave builds a save on disk with three commits and returns the models
// after each commit.
func diskSave(t *testing.T, opts Options) (dir string, states []*model) {
	dir = t.TempDir()
	s := mustOpen(t, dir, opts)
	rng := rand.New(rand.NewPCG(7, 8))
	m := newModel()
	for range 3 {
		randomChanges(t, rng, s, m, 50, 20)
		mustCommit(t, s)
		states = append(states, m.clone())
	}
	must(t, s.Close())
	return dir, states
}

func appendFilePath(t *testing.T, dir string) string {
	t.Helper()
	ents, err := os.ReadDir(filepath.Join(dir, "save", "data"))
	must(t, err)
	return filepath.Join(dir, "save", "data", ents[len(ents)-1].Name())
}

// TestTruncatedTail cuts the last commit at various points.
func TestTruncatedTail(t *testing.T) {
	for _, cut := range []int{1, 8, footerSize, footerSize + 1, 100, 1000} {
		t.Run(fmt.Sprint(cut), func(t *testing.T) {
			dir, states := diskSave(t, Options{})
			p := appendFilePath(t, dir)
			st, err := os.Stat(p)
			must(t, err)
			must(t, os.Truncate(p, st.Size()-int64(cut)))
			s := mustOpen(t, dir, Options{})
			defer s.Close()
			requireMatch(t, s, states[1])
			if r := s.Recovery(); r.TornTailBytes == 0 {
				t.Fatalf("torn tail not reported: %+v", r)
			}
			// The next commit continues cleanly.
			must(t, s.Put(world.ChunkCoord{X: 1000}, 1, []byte("after")))
			mustCommit(t, s)
		})
	}
}

// TestGarbageAfterTail appends junk (a torn write that never completed).
func TestGarbageAfterTail(t *testing.T) {
	dir, states := diskSave(t, Options{})
	p := appendFilePath(t, dir)
	f, err := os.OpenFile(p, os.O_APPEND|os.O_WRONLY, 0)
	must(t, err)
	_, err = f.Write([]byte("TRLR\x10\x00\x00\x00 partial commit garbage ULTRCMIT"))
	must(t, err)
	must(t, f.Close())
	s := mustOpen(t, dir, Options{})
	requireMatch(t, s, states[2])
	must(t, s.Close())
	st, _ := os.Stat(p)
	s = mustOpen(t, dir, Options{})
	defer s.Close()
	if st2, _ := os.Stat(p); st2.Size() != st.Size() || s.Recovery().TornTailBytes != 0 {
		t.Fatal("garbage not truncated by the first open")
	}
}

// corruptAt flips one byte of a file.
func corruptAt(t *testing.T, path string, off int64) {
	t.Helper()
	f, err := os.OpenFile(path, os.O_RDWR, 0)
	must(t, err)
	defer f.Close()
	b := make([]byte, 1)
	_, err = f.ReadAt(b, off)
	must(t, err)
	b[0] ^= 0x5A
	_, err = f.WriteAt(b, off)
	must(t, err)
}

func TestCorruptRecordIsIsolated(t *testing.T) {
	dir, states := diskSave(t, Options{})
	s := mustOpen(t, dir, Options{})
	// Pick a record of the last state and damage its payload byte.
	var victim recKey
	var l loc
	for k := range states[2].recs {
		if ll, ok := s.cur.index.lookup(k.c, k.kind); ok && ll.size > 20 {
			victim, l = k, ll
			break
		}
	}
	path := filepath.Join(dir, filepath.FromSlash(s.dataPath(l.file)))
	must(t, s.Close())
	corruptAt(t, path, int64(l.off)+int64(l.size)-3) // inside the payload

	s = mustOpen(t, dir, Options{})
	defer s.Close()
	if _, _, err := s.Get(victim.c, victim.kind); !errors.Is(err, ErrCorrupt) {
		t.Fatalf("corrupt record: err=%v, want ErrCorrupt", err)
	}
	want := states[2].clone()
	delete(want.recs, victim)
	for k, v := range want.recs {
		got, ok, err := s.Get(k.c, k.kind)
		if err != nil || !ok || string(got) != string(v) {
			t.Fatalf("intact record %v unreadable: %v", k, err)
		}
	}
	bad, err := s.Verify()
	must(t, err)
	if len(bad) != 1 || bad[0].RecordRef != (RecordRef{victim.c, victim.kind}) {
		t.Fatalf("Verify reported %v, want exactly %v", bad, victim)
	}
}

// TestCorruptTrailerFallsBackToScan damages an older trailer in the middle
// of the chain; the file is re-indexed by scanning records, losing nothing.
func TestCorruptTrailerFallsBackToScan(t *testing.T) {
	dir, states := diskSave(t, Options{})
	s := mustOpen(t, dir, Options{})
	p := filepath.Join(dir, filepath.FromSlash(s.dataPath(s.cur.m.appendFile)))
	f := s.cur.files[s.cur.m.appendFile]
	last, err := readTrailerAt(f, s.cur.m.files[len(s.cur.m.files)-1].length)
	must(t, err)
	prev, err := readTrailerAt(f, last.recordsStart)
	must(t, err)
	must(t, s.Close())
	corruptAt(t, p, int64(prev.start)+trailerHeadSize+40) // inside the index entries

	s = mustOpen(t, dir, Options{})
	defer s.Close()
	requireMatch(t, s, states[2])
	if r := s.Recovery(); r.FallbackScans != 1 {
		t.Fatalf("recovery %+v, want one fallback scan", r)
	}
}

// TestCorruptRecordHeaderInScan damages a trailer and a record header: the
// scan resynchronizes after the damaged record and keeps everything else.
func TestCorruptRecordHeaderInScan(t *testing.T) {
	dir, _ := diskSave(t, Options{})
	s := mustOpen(t, dir, Options{})
	id := s.cur.m.appendFile
	p := filepath.Join(dir, filepath.FromSlash(s.dataPath(id)))
	f := s.cur.files[id]
	last, err := readTrailerAt(f, s.cur.m.files[len(s.cur.m.files)-1].length)
	must(t, err)
	prev, err := readTrailerAt(f, last.recordsStart)
	must(t, err)
	// Pick a record in the last commit that is still live.
	var victim indexEntry
	for _, e := range last.entries {
		if l, ok := s.cur.index.lookup(e.c, Kind(e.kind)); ok && e.op == opPut && l.off == e.off {
			victim = e
			break
		}
	}
	want := map[recKey][]byte{}
	for k := range s.cur.index.recs {
		if k.c == victim.c && k.kind == Kind(victim.kind) {
			continue
		}
		d, _, err := s.Get(k.c, k.kind)
		must(t, err)
		want[k] = d
	}
	must(t, s.Close())
	corruptAt(t, p, int64(prev.start)+trailerHeadSize+40)
	corruptAt(t, p, int64(victim.off)+4) // flags byte: header no longer parses

	s = mustOpen(t, dir, Options{})
	defer s.Close()
	r := s.Recovery()
	if r.FallbackScans != 1 || r.CorruptRegions == 0 {
		t.Fatalf("recovery %+v", r)
	}
	for k, v := range want {
		got, ok, err := s.Get(k.c, k.kind)
		if err != nil || !ok || string(got) != string(v) {
			t.Fatalf("record %v: ok=%v err=%v", k, ok, err)
		}
	}
}

// TestCorruptNewestTrailer: bit rot in the newest commit's trailer makes
// the previous commit the newest valid state (reported as a torn tail).
func TestCorruptNewestTrailer(t *testing.T) {
	dir, states := diskSave(t, Options{})
	p := appendFilePath(t, dir)
	st, err := os.Stat(p)
	must(t, err)
	corruptAt(t, p, st.Size()-footerSize-10)
	s := mustOpen(t, dir, Options{})
	defer s.Close()
	requireMatch(t, s, states[1])
	if s.Recovery().TornTailBytes == 0 {
		t.Fatal("not reported")
	}
}

func TestCorruptSnapshotDisablesGC(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{})
	must(t, s.Put(world.ChunkCoord{}, 1, []byte("v1")))
	mustCommit(t, s)
	must(t, s.Snapshot("old"))
	must(t, s.ResetWorld())
	mustCommit(t, s)
	must(t, s.Close())
	snapPath := filepath.Join(dir, "save", "snapshots", snapFileName("old"))
	corruptAt(t, snapPath, 12)
	s = mustOpen(t, dir, Options{})
	if len(s.Recovery().Notes) == 0 || !s.gcUnsafe {
		t.Fatal("corrupt snapshot not reported")
	}
	must(t, s.Close())
	// The data file the snapshot referenced must still exist.
	if _, err := os.Stat(filepath.Join(dir, "save", "data", "0000000001.dat")); err != nil {
		t.Fatalf("file referenced by unreadable snapshot was deleted: %v", err)
	}
}

// TestCompactDropsCorruptRecord: compaction verifies what it copies; a
// corrupt record is dropped and reported instead of being carried along.
func TestCompactDropsCorruptRecord(t *testing.T) {
	opts := Options{RollSize: 4 << 10}
	dir, states := diskSave(t, opts)
	s := mustOpen(t, dir, opts)
	appendID := s.cur.m.appendFile
	var victim recKey
	var l loc
	for k := range states[2].recs {
		if ll, ok := s.cur.index.lookup(k.c, k.kind); ok && ll.file != appendID && ll.size > 20 {
			victim, l = k, ll
			break
		}
	}
	if l.size == 0 {
		t.Fatal("no record in a sealed file")
	}
	path := filepath.Join(dir, filepath.FromSlash(s.dataPath(l.file)))
	must(t, s.Close())
	corruptAt(t, path, int64(l.off)+int64(l.size)-2)
	s = mustOpen(t, dir, opts)
	st, err := s.compact(true)
	must(t, err)
	if len(st.DroppedCorrupt) != 1 || st.DroppedCorrupt[0] != (RecordRef{victim.c, victim.kind}) {
		t.Fatalf("dropped %v, want %v", st.DroppedCorrupt, victim)
	}
	want := states[2].clone()
	delete(want.recs, victim)
	requireMatch(t, s, want)
	must(t, s.Close())
	s = mustOpen(t, dir, opts)
	defer s.Close()
	requireMatch(t, s, want)
}

func TestKindRange(t *testing.T) {
	s := OpenMemory()
	defer s.Close()
	if err := s.Put(world.ChunkCoord{}, MaxKind+1, nil); !errors.Is(err, ErrInvalidKind) {
		t.Fatalf("Put kind %d: %v", MaxKind+1, err)
	}
	if err := s.Delete(world.ChunkCoord{}, 200); !errors.Is(err, ErrInvalidKind) {
		t.Fatalf("Delete kind 200: %v", err)
	}
	c := world.ChunkCoord{X: -1 << 31, Z: 1<<31 - 1}
	for _, k := range []Kind{0, MaxKind} {
		must(t, s.Put(c, k, []byte{byte(k)}))
	}
	mustCommit(t, s)
	if got := s.Kinds(c); len(got) != 2 || got[0] != 0 || got[1] != MaxKind {
		t.Fatalf("kinds %v", got)
	}
}
