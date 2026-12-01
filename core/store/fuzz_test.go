package store

import (
	"math"
	"os"
	"path/filepath"
	"testing"

	"ultrareal/core/world"
)

func fixtureFile(t testing.TB, rel string) []byte {
	b, err := os.ReadFile(filepath.Join(fixtureDir, "save", filepath.FromSlash(rel)))
	if err != nil {
		t.Fatal(err)
	}
	return b
}

// FuzzOpenDataFile opens a save whose newest data file has arbitrary
// content. Opening, listing, reading and verifying must never panic and
// must never return data that fails its checksum.
func FuzzOpenDataFile(f *testing.F) {
	data := fixtureFile(f, "data/0000000002.dat")
	f.Add(data)
	f.Add(data[:len(data)-1])
	f.Add(data[:len(data)/2])
	f.Add(data[:fileHeaderSize])
	f.Add([]byte{})
	f.Fuzz(func(t *testing.T, b []byte) {
		fs := newMemFS()
		must(t, fs.MkdirAll("save/data"))
		must(t, fs.MkdirAll("save/events"))
		w, err := fs.OpenFile("save/data/0000000002.dat", os.O_RDWR|os.O_CREATE)
		must(t, err)
		_, err = w.WriteAt(b, 0)
		must(t, err)
		ev, err := fs.OpenFile("save/events/0000000001.evl", os.O_RDWR|os.O_CREATE)
		must(t, err)
		_, err = ev.WriteAt(fixtureFile(t, "events/0000000001.evl"), 0)
		must(t, err)
		s, err := Open("", memOpts(fs))
		if err != nil {
			return
		}
		defer s.Close()
		for c := range s.Chunks() {
			for _, k := range s.Kinds(c) {
				_, _, _ = s.Get(c, k)
			}
		}
		for _, err := range s.Events(math.Inf(-1), math.Inf(1)) {
			if err != nil {
				break
			}
		}
		_, _ = s.Verify()
		// The store stays writable after whatever it recovered from.
		must(t, s.PutMeta("k", []byte("v")))
		if _, err := s.Commit(); err != nil {
			t.Fatalf("commit after open: %v", err)
		}
	})
}

// FuzzDecoders feeds arbitrary bytes to every decoder of on-disk structures.
func FuzzDecoders(f *testing.F) {
	data := fixtureFile(f, "data/0000000002.dat")
	f.Add(data)
	f.Add(data[len(data)-200:])
	f.Add(fixtureFile(f, "snapshots/7374617274.snap"))
	f.Add(fixtureFile(f, "events/0000000001.evl"))
	f.Fuzz(func(t *testing.T, b []byte) {
		_, _ = decodeManifest(b)
		_, _, _ = decodeSnapshot(b)
		_, _ = parseTrailer(b, 100)
		_, _, _ = parseFileHeader(b, magicData)
		if h, _, err := parseRecordHeader(b); err == nil && len(b) >= h.size() && checkRecord(b[:h.size()]) {
			if h.op != opPut && h.stored != 0 {
				t.Fatal("valid tombstone with payload")
			}
		}
		if len(b) >= fileHeaderSize {
			entries, _, _ := scanRecords(b)
			for _, e := range entries {
				if e.end() > uint64(len(b)) {
					t.Fatal("scan returned a record beyond the input")
				}
			}
		}
		if h, err := parseEventBlockHead(b); err == nil && len(b) >= eventBlockHeader+int(h.stored) && h.codec == codecRaw {
			_ = decodeEvents(b[eventBlockHeader:eventBlockHeader+int(h.stored)], h.count, func(float64, []byte) bool { return true })
		}
	})
}

// TestRecordRoundTrip checks encoder/decoder symmetry of every structure.
func TestRecordRoundTrip(t *testing.T) {
	m := &manifest{version: 1, seq: 9, nextFileID: 10, appendFile: 4, eventAppendFile: 5,
		files:  []fileRef{{2, 100}, {4, 0}},
		meta:   map[string][]byte{"a": {1}, "b": nil},
		events: []eventFileRef{{fileRef{5, 64}, 1, 2, 3}}}
	m2, err := decodeManifest(m.encode())
	if err != nil {
		t.Fatal(err)
	}
	if string(m2.encode()) != string(m.encode()) {
		t.Fatal("manifest round trip differs")
	}
	name, m3, err := decodeSnapshot(encodeSnapshot("snap", m))
	if err != nil || name != "snap" || string(m3.encode()) != string(m.encode()) {
		t.Fatalf("snapshot round trip: %v", err)
	}
	tr := &trailer{seq: 3, prev: 30, recordsStart: 40, flags: trlHasManifest, manifest: m.encode(),
		entries: []indexEntry{{recordHeader: recordHeader{op: opPut, kind: 2, codec: 1, c: world.ChunkCoord{X: -3, Z: 70000}, rawLen: 9, stored: 5}, off: 900}}}
	b := appendTrailer(nil, tr, 1000)
	tr2, err := parseTrailer(b, 1000)
	if err != nil || tr2.seq != 3 || tr2.prev != 30 || len(tr2.entries) != 1 || tr2.entries[0] != tr.entries[0] {
		t.Fatalf("trailer round trip: %v %+v", err, tr2)
	}
	for i := range b { // every single-byte corruption is detected
		c := append([]byte(nil), b...)
		c[i] ^= 1
		if _, err := parseTrailer(c, 1000); err == nil {
			t.Fatalf("corruption at byte %d not detected", i)
		}
	}
}
