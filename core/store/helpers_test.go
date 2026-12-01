package store

import (
	"bytes"
	"fmt"
	"maps"
	"math"
	"math/rand/v2"
	"slices"
	"testing"

	"ultrareal/core/world"
)

// model is the expected logical content of a store.
type model struct {
	recs   map[recKey][]byte
	meta   map[string][]byte
	events []Event
}

func newModel() *model {
	return &model{recs: map[recKey][]byte{}, meta: map[string][]byte{}}
}

func (m *model) clone() *model {
	return &model{recs: maps.Clone(m.recs), meta: maps.Clone(m.meta), events: slices.Clone(m.events)}
}

func (m *model) chunks() []world.ChunkCoord {
	set := map[world.ChunkCoord]bool{}
	for k := range m.recs {
		set[k.c] = true
	}
	return slices.SortedFunc(maps.Keys(set), cmpChunk)
}

// diff returns "" if s matches m, else a description of the first mismatch.
func (m *model) diff(s *Store) string {
	got := slices.Collect(s.Chunks())
	want := m.chunks()
	if !slices.Equal(got, want) {
		return fmt.Sprintf("chunks: got %d %v, want %d %v", len(got), head(got), len(want), head(want))
	}
	for k, v := range m.recs {
		d, ok, err := s.Get(k.c, k.kind)
		if err != nil || !ok || !bytes.Equal(d, v) {
			return fmt.Sprintf("get %v/%d: ok=%v err=%v len=%d want len %d", k.c, k.kind, ok, err, len(d), len(v))
		}
	}
	for _, c := range want {
		var kinds []Kind
		for k := range m.recs {
			if k.c == c {
				kinds = append(kinds, k.kind)
			}
		}
		slices.Sort(kinds)
		if g := s.Kinds(c); !slices.Equal(g, kinds) {
			return fmt.Sprintf("kinds %v: got %v want %v", c, g, kinds)
		}
	}
	for k, v := range m.meta {
		d, ok, err := s.GetMeta(k)
		if err != nil || !ok || !bytes.Equal(d, v) {
			return fmt.Sprintf("meta %q: ok=%v err=%v", k, ok, err)
		}
	}
	if keys := s.MetaKeys(); !slices.Equal(keys, slices.Sorted(maps.Keys(m.meta))) {
		return fmt.Sprintf("meta keys %v want %d keys", keys, len(m.meta))
	}
	var evs []Event
	for e, err := range s.Events(math.Inf(-1), math.Inf(1)) {
		if err != nil {
			return fmt.Sprintf("events: %v", err)
		}
		evs = append(evs, e)
	}
	if len(evs) != len(m.events) {
		return fmt.Sprintf("events: got %d want %d", len(evs), len(m.events))
	}
	for i := range evs {
		if evs[i].SimTime != m.events[i].SimTime || !bytes.Equal(evs[i].Payload, m.events[i].Payload) {
			return fmt.Sprintf("event %d differs", i)
		}
	}
	return ""
}

func head[T any](s []T) []T { return s[:min(len(s), 5)] }

func requireMatch(t *testing.T, s *Store, m *model) {
	t.Helper()
	if d := m.diff(s); d != "" {
		t.Fatal(d)
	}
}

// payload returns a deterministic pseudo-realistic record: structured float
// data with repetition, so it compresses like real deltas do.
func payload(rng *rand.Rand, size int) []byte {
	b := make([]byte, 0, size)
	base := rng.Float32() * 100
	for len(b) < size {
		v := base + float32(rng.IntN(16))*0.25
		b = le.AppendUint32(b, math.Float32bits(v))
		b = append(b, byte(rng.IntN(4)))
	}
	return b[:size]
}

// randomChanges applies n random operations to s and m.
func randomChanges(t testing.TB, rng *rand.Rand, s *Store, m *model, n, chunkRange int) {
	t.Helper()
	for range n {
		c := world.ChunkCoord{X: int32(rng.IntN(chunkRange) - chunkRange/2), Z: int32(rng.IntN(chunkRange) - chunkRange/2)}
		kind := Kind(1 + rng.IntN(6))
		var err error
		switch r := rng.IntN(100); {
		case r < 70:
			sizes := []int{0, 7, 50, 200, 1500, 9000}
			d := payload(rng, sizes[rng.IntN(len(sizes))])
			err = s.Put(c, kind, d)
			m.recs[recKey{c, kind}] = d
		case r < 82:
			err = s.Delete(c, kind)
			delete(m.recs, recKey{c, kind})
		case r < 88:
			err = s.DeleteChunk(c)
			for k := range m.recs {
				if k.c == c {
					delete(m.recs, k)
				}
			}
		case r < 94:
			k := fmt.Sprintf("k%d", rng.IntN(5))
			v := payload(rng, rng.IntN(40))
			err = s.PutMeta(k, v)
			m.meta[k] = v
		default:
			tm := float64(len(m.events))
			if len(m.events) > 0 {
				tm = m.events[len(m.events)-1].SimTime + rng.Float64()
			}
			p := payload(rng, rng.IntN(64))
			err = s.AppendEvent(tm, p)
			m.events = append(m.events, Event{tm, p})
		}
		if err != nil {
			t.Fatal(err)
		}
	}
}

func mustCommit(t testing.TB, s *Store) Stats {
	t.Helper()
	st, err := s.Commit()
	if err != nil {
		t.Fatal(err)
	}
	return st
}

func mustOpen(t testing.TB, dir string, opts Options) *Store {
	t.Helper()
	s, err := Open(dir, opts)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

// memOpts returns options that open a store on fs (no lock).
func memOpts(fs fsys) Options { return Options{fs: fs, noLock: true} }
