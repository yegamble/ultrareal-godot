package store

import (
	"encoding/binary"
	"fmt"
	"math"
	"math/rand/v2"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"ultrareal/core/world"
)

// typicalDelta returns the records of a typically modified chunk: a few
// moved props (49 B each), some terrain edits (32 B each) and, for every
// third chunk, building damage. Content is structured like the real
// encodings (ids, float64 world positions, quantized values).
func typicalDelta(rng *rand.Rand, c world.ChunkCoord) map[Kind][]byte {
	ox, oz := c.Origin()
	out := map[Kind][]byte{}
	var props []byte
	id := rng.Uint64() >> 4
	for range 1 + rng.IntN(12) {
		id += uint64(1 + rng.IntN(4))
		props = binary.LittleEndian.AppendUint64(props, id)
		for _, v := range []float64{ox + rng.Float64()*64, 20 + rng.Float64()*3, oz + rng.Float64()*64} {
			props = binary.LittleEndian.AppendUint64(props, math.Float64bits(v))
		}
		yaw := rng.Float64() * math.Pi
		for _, q := range []float32{0, float32(math.Sin(yaw / 2)), 0, float32(math.Cos(yaw / 2))} {
			props = binary.LittleEndian.AppendUint32(props, math.Float32bits(q))
		}
		props = append(props, 1)
	}
	out[KindProps] = props
	var terr []byte
	for range 1 + rng.IntN(8) {
		for _, v := range []float64{ox + rng.Float64()*64, 20 + rng.Float64()*5, oz + rng.Float64()*64} {
			terr = binary.LittleEndian.AppendUint64(terr, math.Float64bits(v))
		}
		terr = binary.LittleEndian.AppendUint32(terr, math.Float32bits([]float32{0.5, 1, 2}[rng.IntN(3)]))
		terr = binary.LittleEndian.AppendUint32(terr, math.Float32bits([]float32{-0.25, -0.5, 0.25}[rng.IntN(3)]))
	}
	out[KindTerrain] = terr
	if rng.IntN(3) == 0 {
		var dmg []byte
		comp := uint32(0)
		for range 4 + rng.IntN(60) {
			comp += 1 + uint32(rng.IntN(3))
			dmg = binary.LittleEndian.AppendUint32(dmg, comp)
			dmg = append(dmg, 1)
			dmg = binary.LittleEndian.AppendUint32(dmg, math.Float32bits(float32(rng.IntN(100))/100))
		}
		out[KindBuildings] = dmg
	}
	return out
}

func coordOf(i, n int) world.ChunkCoord {
	side := int(math.Ceil(math.Sqrt(float64(n))))
	return world.ChunkCoord{X: int32(i%side - side/2), Z: int32(i/side - side/2)}
}

// buildWorld writes n typically modified chunks to s.
func buildWorld(tb testing.TB, s *Store, n int) (raw int64) {
	rng := rand.New(rand.NewPCG(uint64(n), 77))
	for i := range n {
		c := coordOf(i, n)
		for k, v := range typicalDelta(rng, c) {
			must(tb, s.Put(c, k, v))
			raw += int64(len(v))
		}
		if (i+1)%20000 == 0 {
			mustCommit(tb, s)
		}
	}
	mustCommit(tb, s)
	return raw
}

var worldSizes = []int{1_000, 10_000, 100_000}

func BenchmarkPut(b *testing.B) {
	s := OpenMemory()
	defer s.Close()
	v := make([]byte, 500)
	b.ReportAllocs()
	b.SetBytes(int64(len(v)))
	i := 0
	for b.Loop() {
		must(b, s.Put(world.ChunkCoord{X: int32(i & 1023)}, KindProps, v))
		i++
	}
}

// BenchmarkGet reads one committed record of a random chunk from an on-disk
// save (warm OS page cache).
func BenchmarkGet(b *testing.B) {
	for _, n := range worldSizes {
		b.Run(fmt.Sprintf("chunks=%d", n), func(b *testing.B) {
			s := mustOpen(b, b.TempDir(), Options{})
			defer s.Close()
			buildWorld(b, s, n)
			rng := rand.New(rand.NewPCG(1, 1))
			b.ReportAllocs()
			for b.Loop() {
				c := coordOf(rng.IntN(n), n)
				if _, ok, err := s.Get(c, KindProps); err != nil || !ok {
					b.Fatal(ok, err)
				}
			}
		})
	}
}

// BenchmarkCommit measures an incremental save touching k chunks in an
// on-disk world of n chunks, including fsync.
func BenchmarkCommit(b *testing.B) {
	for _, n := range []int{1_000, 100_000} {
		for _, k := range []int{1, 20, 200} {
			b.Run(fmt.Sprintf("chunks=%d/touched=%d", n, k), func(b *testing.B) {
				s := mustOpen(b, b.TempDir(), Options{})
				defer s.Close()
				buildWorld(b, s, n)
				rng := rand.New(rand.NewPCG(2, 2))
				deltas := make([]map[Kind][]byte, k)
				for i := range deltas {
					deltas[i] = typicalDelta(rng, world.ChunkCoord{})
				}
				b.ReportAllocs()
				var written int64
				for b.Loop() {
					for i := range k {
						c := coordOf(rng.IntN(n), n)
						for kind, v := range deltas[i] {
							must(b, s.Put(c, kind, v))
						}
					}
					st := mustCommit(b, s)
					written += st.BytesWritten
				}
				b.ReportMetric(float64(written)/float64(b.N), "B/commit")
			})
		}
	}
}

// BenchmarkCommitMemory is the CPU cost of a commit without disk I/O.
func BenchmarkCommitMemory(b *testing.B) {
	for _, k := range []int{1, 20, 200} {
		b.Run(fmt.Sprintf("touched=%d", k), func(b *testing.B) {
			s := OpenMemory()
			defer s.Close()
			buildWorld(b, s, 10_000)
			rng := rand.New(rand.NewPCG(3, 3))
			deltas := make([]map[Kind][]byte, k)
			for i := range deltas {
				deltas[i] = typicalDelta(rng, world.ChunkCoord{})
			}
			b.ReportAllocs()
			for b.Loop() {
				for i := range k {
					for kind, v := range deltas[i] {
						must(b, s.Put(coordOf(rng.IntN(10_000), 10_000), kind, v))
					}
				}
				mustCommit(b, s)
			}
		})
	}
}

// BenchmarkOpen measures reopening an on-disk save of n chunks.
func BenchmarkOpen(b *testing.B) {
	for _, n := range worldSizes {
		b.Run(fmt.Sprintf("chunks=%d", n), func(b *testing.B) {
			dir := b.TempDir()
			s := mustOpen(b, dir, Options{})
			buildWorld(b, s, n)
			must(b, s.Close())
			b.ReportAllocs()
			for b.Loop() {
				s := mustOpen(b, dir, Options{})
				must(b, s.Close())
			}
		})
	}
}

// BenchmarkIndexMemory reports the heap held by an open store per record
// (the whole record index lives in memory).
func BenchmarkIndexMemory(b *testing.B) {
	for _, n := range worldSizes {
		b.Run(fmt.Sprintf("chunks=%d", n), func(b *testing.B) {
			dir := b.TempDir()
			s := mustOpen(b, dir, Options{})
			buildWorld(b, s, n)
			recs := 0
			for c := range s.Chunks() {
				recs += len(s.Kinds(c))
			}
			must(b, s.Close())
			var held uint64
			for b.Loop() {
				var before, after runtime.MemStats
				runtime.GC()
				runtime.ReadMemStats(&before)
				s := mustOpen(b, dir, Options{})
				runtime.GC()
				runtime.ReadMemStats(&after)
				held = after.HeapAlloc - before.HeapAlloc
				must(b, s.Close())
			}
			b.ReportMetric(float64(held)/float64(recs), "heap-B/record")
		})
	}
}

// BenchmarkOpenSmall reopens a save of 10^6 chunks with one ~70 B record each.
func BenchmarkOpenSmall(b *testing.B) {
	dir := b.TempDir()
	s := mustOpen(b, dir, Options{})
	v := make([]byte, 70)
	for i := range 1_000_000 {
		v[0], v[1], v[2] = byte(i), byte(i>>8), byte(i>>16)
		must(b, s.Put(coordOf(i, 1_000_000), KindProps, v))
		if (i+1)%5000 == 0 {
			mustCommit(b, s)
		}
	}
	mustCommit(b, s)
	must(b, s.Close())
	b.ReportAllocs()
	for b.Loop() {
		s := mustOpen(b, dir, Options{})
		must(b, s.Close())
	}
}

// BenchmarkDiskSize reports bytes on disk per modified chunk for typical
// deltas (and the raw payload bytes for comparison).
func BenchmarkDiskSize(b *testing.B) {
	for _, n := range worldSizes {
		b.Run(fmt.Sprintf("chunks=%d", n), func(b *testing.B) {
			var disk, raw int64
			for b.Loop() {
				dir := b.TempDir()
				s := mustOpen(b, dir, Options{})
				raw = buildWorld(b, s, n)
				must(b, s.Close())
				disk = 0
				ents, err := os.ReadDir(filepath.Join(dir, "save", "data"))
				must(b, err)
				for _, e := range ents {
					info, err := e.Info()
					must(b, err)
					disk += info.Size()
				}
			}
			b.ReportMetric(float64(disk)/float64(n), "disk-B/chunk")
			b.ReportMetric(float64(raw)/float64(n), "raw-B/chunk")
		})
	}
}
