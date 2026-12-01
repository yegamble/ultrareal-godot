package store

import (
	"bytes"
	"errors"
	"io/fs"
	"maps"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"ultrareal/core/world"
)

const fixtureDir = "testdata/format-v1"

// writeFixture writes the deterministic format-1 fixture scenario and
// returns the final state and the state captured by snapshot "start".
func writeFixture(t testing.TB, s *Store) (final, start *model) {
	rng := rand.New(rand.NewPCG(2026, 1))
	m := newModel()
	put := func(c world.ChunkCoord, k Kind, d []byte) {
		must(t, s.Put(c, k, d))
		m.recs[recKey{c, k}] = d
	}
	must(t, s.PutMeta("config", []byte(`{"seed":"12345","preset":"village"}`)))
	m.meta["config"] = []byte(`{"seed":"12345","preset":"village"}`)
	for i := range 12 {
		c := world.ChunkCoord{X: int32(i%4 - 2), Z: int32(i / 4)}
		put(c, KindTerrain, payload(rng, 40+i*10))
		if i%3 == 0 {
			put(c, KindBuildings, payload(rng, 120))
		}
	}
	for i := range 3 {
		must(t, s.AppendEvent(float64(i), []byte{byte(i)}))
		m.events = append(m.events, Event{float64(i), []byte{byte(i)}})
	}
	mustCommit(t, s)
	must(t, s.Snapshot("start"))
	start = m.clone()
	put(world.ChunkCoord{X: -2, Z: 0}, KindTerrain, []byte("re-edited"))
	put(world.ChunkCoord{X: 9, Z: -9}, KindVegetation, []byte{1, 2, 3})
	must(t, s.Delete(world.ChunkCoord{X: -1, Z: 0}, KindTerrain))
	delete(m.recs, recKey{world.ChunkCoord{X: -1, Z: 0}, KindTerrain})
	must(t, s.DeleteChunk(world.ChunkCoord{X: 1, Z: 0}))
	for k := range m.recs {
		if k.c == (world.ChunkCoord{X: 1, Z: 0}) {
			delete(m.recs, k)
		}
	}
	must(t, s.AppendEvent(7.5, []byte("late")))
	m.events = append(m.events, Event{7.5, []byte("late")})
	must(t, s.PutMeta("sim_time", []byte("7.5")))
	m.meta["sim_time"] = []byte("7.5")
	mustCommit(t, s)
	return m, start
}

// fixtureOpts: the fixture is stored uncompressed so its bytes do not depend
// on the zstd encoder version (decoding zstd is covered elsewhere).
func fixtureOpts(fs fsys) Options {
	o := memOpts(fs)
	o.Compression = CompressNone
	return o
}

// memFiles returns all files below dir in a memFS.
func memFiles(m *memFS, dir string) map[string][]byte {
	out := map[string][]byte{}
	for n, ino := range m.names {
		if strings.HasPrefix(n, dir+"/") {
			out[strings.TrimPrefix(n, dir+"/")] = ino.data
		}
	}
	return out
}

// TestFormatV1Golden pins the byte-level format: writing the fixture
// scenario must reproduce testdata/format-v1 exactly. Regenerate with
// STORE_UPDATE_GOLDEN=1 only for an intentional format change (which
// also needs a FormatVersion bump and a migration).
func TestFormatV1Golden(t *testing.T) {
	m := newMemFS()
	s := mustOpen(t, "", fixtureOpts(m))
	writeFixture(t, s)
	must(t, s.Close())
	got := memFiles(m, "save")
	if os.Getenv("STORE_UPDATE_GOLDEN") != "" {
		must(t, os.RemoveAll(fixtureDir))
		for n, b := range got {
			p := filepath.Join(fixtureDir, "save", filepath.FromSlash(n))
			must(t, os.MkdirAll(filepath.Dir(p), 0o755))
			must(t, os.WriteFile(p, b, 0o644))
		}
	}
	want := map[string][]byte{}
	root := filepath.Join(fixtureDir, "save")
	must(t, filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		b, err := os.ReadFile(p)
		rel, _ := filepath.Rel(root, p)
		want[filepath.ToSlash(rel)] = b
		return err
	}))
	if len(got) != len(want) {
		t.Fatalf("files: got %v, want %v", slices.Sorted(maps.Keys(got)), slices.Sorted(maps.Keys(want)))
	}
	for n, b := range want {
		if !bytes.Equal(got[n], b) {
			t.Errorf("%s differs from the golden file (%d vs %d bytes)", n, len(got[n]), len(b))
		}
	}
}

// copyFixture copies the committed format-1 fixture to a fresh directory.
func copyFixture(t *testing.T) string {
	dst := t.TempDir()
	must(t, filepath.WalkDir(fixtureDir, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(fixtureDir, p)
		if d.IsDir() {
			return os.MkdirAll(filepath.Join(dst, rel), 0o755)
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		return os.WriteFile(filepath.Join(dst, rel), b, 0o644)
	}))
	return dst
}

func fixtureModels(t *testing.T) (final, start *model) {
	return writeFixture(t, OpenMemory())
}

func TestReadFormatV1Fixture(t *testing.T) {
	final, start := fixtureModels(t)
	s := mustOpen(t, copyFixture(t), Options{})
	defer s.Close()
	requireMatch(t, s, final)
	must(t, s.Restore("start"))
	requireMatch(t, s, start)
}

// v2Migration is a synthetic format-2 upgrade: terrain records gain a
// trailing version byte and a meta marker is added.
var v2Migration = migration{
	from: 1,
	record: func(c world.ChunkCoord, kind Kind, data []byte) ([]byte, error) {
		if kind == KindTerrain {
			return append(slices.Clone(data), 0xEE), nil
		}
		return data, nil
	},
	meta: func(meta map[string][]byte) error {
		meta["migrated_from"] = []byte("1")
		return nil
	},
}

func migrated(m *model) *model {
	out := m.clone()
	for k, v := range out.recs {
		if k.kind == KindTerrain {
			out.recs[k] = append(slices.Clone(v), 0xEE)
		}
	}
	out.meta["migrated_from"] = []byte("1")
	return out
}

func v2Opts() Options { return Options{formatVersion: 2, migrations: []migration{v2Migration}} }

func TestMigrateV1FixtureToV2(t *testing.T) {
	final, start := fixtureModels(t)
	dir := copyFixture(t)
	s := mustOpen(t, dir, v2Opts())
	requireMatch(t, s, migrated(final))
	// Data written by the migrated store carries version 2.
	hdr := make([]byte, fileHeaderSize)
	must(t, readFull(s.cur.files[s.cur.m.files[0].id], hdr, 0))
	if v, _, err := parseFileHeader(hdr, magicData); err != nil || v != 2 {
		t.Fatalf("migrated file header version %d (%v)", v, err)
	}
	must(t, s.Restore("start"))
	requireMatch(t, s, migrated(start))
	must(t, s.Close())
	for _, leftover := range []string{"save.migrating", "save.old"} {
		if _, err := os.Stat(filepath.Join(dir, leftover)); err == nil {
			t.Fatalf("%s left behind", leftover)
		}
	}
	// A format-1 build refuses the migrated save instead of misreading it.
	if _, err := Open(dir, Options{}); !errors.Is(err, ErrFormatTooNew) {
		t.Fatalf("v1 reader on v2 save: %v", err)
	}
	// Reopening at v2 does not migrate again.
	s = mustOpen(t, dir, v2Opts())
	defer s.Close()
	requireMatch(t, s, migrated(start))
}

func TestMigrationNeedsPath(t *testing.T) {
	dir := copyFixture(t)
	opts := Options{formatVersion: 3, migrations: []migration{v2Migration}}
	if _, err := Open(dir, opts); err == nil {
		t.Fatal("opened a v1 save at v3 without a 2->3 migration")
	}
	// The failed attempt left the save usable at its own version.
	s := mustOpen(t, dir, Options{})
	defer s.Close()
	final, _ := fixtureModels(t)
	requireMatch(t, s, final)
}

// TestMigrationCrash interrupts a migration at every file-system operation;
// the next open must end with the completely migrated save.
func TestMigrationCrash(t *testing.T) {
	final, _ := fixtureModels(t)
	want := migrated(final)
	points := 0
	for failAt := 1; ; failAt++ {
		fs := newCrashFS()
		s := mustOpen(t, "", fixtureOpts(fs))
		writeFixture(t, s)
		must(t, s.Close())
		opts := v2Opts()
		opts.fs, opts.noLock = fs, true
		fs.mu.Lock()
		fs.failOp = fs.ops + failAt
		fs.mu.Unlock()
		s, err := Open("", opts)
		fs.mu.Lock()
		hit := fs.dead
		fs.mu.Unlock()
		if err == nil {
			s.Close()
		}
		fs.crash()
		s, err = Open("", opts)
		if err != nil {
			t.Fatalf("failAt %d: reopen: %v", failAt, err)
		}
		if d := want.diff(s); d != "" {
			t.Fatalf("failAt %d: %s", failAt, d)
		}
		s.Close()
		points = failAt
		if !hit {
			break
		}
	}
	t.Logf("%d crash points", points)
}
