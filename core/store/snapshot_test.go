package store

import (
	"errors"
	"math/rand/v2"
	"os"
	"path/filepath"
	"testing"

	"ultrareal/core/world"
)

func TestSnapshotRestore(t *testing.T) {
	for _, be := range backends {
		t.Run(be.name, func(t *testing.T) {
			rng := rand.New(rand.NewPCG(31, 32))
			s, reopen := be.open(t)
			s.opts.RollSize = 32 << 10
			m := newModel()
			randomChanges(t, rng, s, m, 100, 20)
			mustCommit(t, s)
			must(t, s.Snapshot("s1"))
			m1 := m.clone()
			randomChanges(t, rng, s, m, 100, 20)
			mustCommit(t, s)
			must(t, s.Snapshot("s2"))
			m2 := m.clone()
			randomChanges(t, rng, s, m, 100, 20)
			// Pending changes are discarded by Restore.
			must(t, s.Restore("s1"))
			requireMatch(t, s, m1)
			// Continue the restored timeline; s2 must stay intact.
			cur := m1.clone()
			randomChanges(t, rng, s, cur, 80, 20)
			mustCommit(t, s)
			if _, err := s.compact(true); err != nil {
				t.Fatal(err)
			}
			s.Close()
			s = reopen()
			requireMatch(t, s, cur)
			must(t, s.Restore("s2"))
			requireMatch(t, s, m2)
			s.Close()
			s = reopen()
			defer s.Close()
			requireMatch(t, s, m2)
			if got := s.Snapshots(); len(got) != 2 || got[0].Name != "s1" || got[1].Name != "s2" {
				t.Fatalf("snapshots %+v", got)
			}
			if err := s.Restore("nope"); !errors.Is(err, ErrNotFound) {
				t.Fatal(err)
			}
		})
	}
}

func countFiles(t *testing.T, dir string) (n int, bytes int64) {
	t.Helper()
	for _, sub := range []string{"data", "events"} {
		ents, err := os.ReadDir(filepath.Join(dir, "save", sub))
		must(t, err)
		for _, e := range ents {
			info, err := e.Info()
			must(t, err)
			n++
			bytes += info.Size()
		}
	}
	return n, bytes
}

func TestSnapshotsAreCheapAndPinFiles(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{})
	defer s.Close()
	rng := rand.New(rand.NewPCG(1, 2))
	for i := range 2000 {
		must(t, s.Put(world.ChunkCoord{X: int32(i)}, KindProps, payload(rng, 400)))
	}
	mustCommit(t, s)
	_, before := countFiles(t, dir)
	must(t, s.Snapshot("cheap"))
	st, err := os.Stat(filepath.Join(dir, "save", "snapshots", snapFileName("cheap")))
	must(t, err)
	if st.Size() > 512 {
		t.Fatalf("snapshot file is %d bytes", st.Size())
	}
	// Reset the world: the old data file stays because the snapshot pins it.
	must(t, s.ResetWorld())
	mustCommit(t, s)
	if _, after := countFiles(t, dir); after < before {
		t.Fatal("snapshot-referenced file was deleted")
	}
	must(t, s.DeleteSnapshot("cheap"))
	if _, after := countFiles(t, dir); after >= before {
		t.Fatalf("files not freed after DeleteSnapshot: %d >= %d", after, before)
	}
	if err := s.DeleteSnapshot("cheap"); !errors.Is(err, ErrNotFound) {
		t.Fatal(err)
	}
}

func TestClone(t *testing.T) {
	src := t.TempDir()
	s := mustOpen(t, src, Options{})
	rng := rand.New(rand.NewPCG(41, 42))
	m := newModel()
	randomChanges(t, rng, s, m, 150, 20)
	mustCommit(t, s)
	must(t, s.Snapshot("early"))
	early := m.clone()
	randomChanges(t, rng, s, m, 150, 20)
	mustCommit(t, s)
	randomChanges(t, rng, s, newModel(), 10, 20) // pending: not cloned

	dst := filepath.Join(t.TempDir(), "clone")
	must(t, s.Clone(dst))
	if err := s.Clone(dst); err == nil {
		t.Fatal("clone into a non-empty directory succeeded")
	}
	// Files are shared by hard link where possible.
	a, err := os.Stat(filepath.Join(src, "save", "data", "0000000002.dat"))
	must(t, err)
	b, err := os.Stat(filepath.Join(dst, "save", "data", "0000000002.dat"))
	must(t, err)
	if !os.SameFile(a, b) {
		t.Log("clone copied instead of hard-linking (file system without hard links?)")
	}
	c := mustOpen(t, dst, Options{})
	requireMatch(t, c, m)

	// Both saves evolve independently, including appends to shared files.
	mSrc, mDst := m.clone(), m.clone()
	must(t, s.Close())
	s = mustOpen(t, src, Options{})
	randomChanges(t, rng, s, mSrc, 100, 20)
	mustCommit(t, s)
	randomChanges(t, rng, c, mDst, 100, 20)
	mustCommit(t, c)
	must(t, c.Restore("early"))
	requireMatch(t, c, early)
	must(t, s.Close())
	must(t, c.Close())
	s = mustOpen(t, src, Options{})
	defer s.Close()
	c = mustOpen(t, dst, Options{})
	defer c.Close()
	requireMatch(t, s, mSrc)
	requireMatch(t, c, early)
}

func TestCloneFromMemory(t *testing.T) {
	s := OpenMemory()
	defer s.Close()
	m := newModel()
	randomChanges(t, rand.New(rand.NewPCG(5, 5)), s, m, 100, 10)
	mustCommit(t, s)
	dst := t.TempDir()
	must(t, s.Clone(dst))
	c := mustOpen(t, dst, Options{})
	defer c.Close()
	requireMatch(t, c, m)
}

func TestCompactReclaimsSpace(t *testing.T) {
	dir := t.TempDir()
	s := mustOpen(t, dir, Options{RollSize: 64 << 10})
	defer s.Close()
	rng := rand.New(rand.NewPCG(9, 9))
	m := newModel()
	for range 30 { // overwrite the same 50 chunks repeatedly
		for i := range 50 {
			c := world.ChunkCoord{X: int32(i)}
			d := payload(rng, 1000)
			must(t, s.Put(c, KindBuildings, d))
			m.recs[recKey{c, KindBuildings}] = d
		}
		mustCommit(t, s)
	}
	_, before := countFiles(t, dir)
	st, err := s.Compact()
	must(t, err)
	_, after := countFiles(t, dir)
	if st.FilesIn == 0 || after*2 > before {
		t.Fatalf("compaction %+v: %d -> %d bytes", st, before, after)
	}
	requireMatch(t, s, m)
	// Nothing left to reclaim: a second Compact is a no-op.
	if st, _ := s.Compact(); st.FilesIn != 0 {
		t.Fatalf("second compaction did work: %+v", st)
	}
}

// TestCompactSkipsCleanWorld: sealed files without garbage are not
// rewritten just because there are many of them.
func TestCompactSkipsCleanWorld(t *testing.T) {
	s := mustOpen(t, t.TempDir(), Options{RollSize: 4 << 10})
	defer s.Close()
	rng := rand.New(rand.NewPCG(4, 4))
	for i := range 12 {
		for j := range 8 {
			must(t, s.Put(world.ChunkCoord{X: int32(i), Z: int32(j)}, KindTerrain, payload(rng, 1500)))
		}
		mustCommit(t, s)
	}
	if n := len(s.cur.m.files); n < 10 {
		t.Fatalf("expected many sealed files, got %d", n)
	}
	st, err := s.Compact()
	must(t, err)
	if st.FilesIn != 0 {
		t.Fatalf("clean world was rewritten: %+v", st)
	}
}
