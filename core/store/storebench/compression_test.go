package main

import (
	"testing"

	"github.com/klauspost/compress/zstd"

	"ultrareal/core/world"
)

// BenchmarkEncoderOptions compares zstd encoder settings on typical records
// (one chunk's records of the full profile per iteration).
func BenchmarkEncoderOptions(b *testing.B) {
	var recs [][]byte
	var raw int64
	for i := range 64 {
		c := world.ChunkCoord{X: int32(i)}
		for _, r := range fullProfile.gen(chunkRNG(seed, c, 0), c) {
			if len(r.data) < 8192 { // the common small records
				recs = append(recs, r.data)
				raw += int64(len(r.data))
			}
		}
	}
	variants := []struct {
		name string
		opts []zstd.EOption
	}{
		{"default", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedDefault)}},
		{"default-lowmem", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedDefault), zstd.WithLowerEncoderMem(true)}},
		{"fastest", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedFastest)}},
		{"fastest-lowmem", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedFastest), zstd.WithLowerEncoderMem(true)}},
		{"fastest-window64k", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedFastest), zstd.WithWindowSize(1 << 16)}},
		{"default-window64k", []zstd.EOption{zstd.WithEncoderLevel(zstd.SpeedDefault), zstd.WithWindowSize(1 << 16)}},
	}
	for _, v := range variants {
		b.Run(v.name, func(b *testing.B) {
			e, err := zstd.NewWriter(nil, append(v.opts, zstd.WithEncoderCRC(false), zstd.WithEncoderConcurrency(1))...)
			if err != nil {
				b.Fatal(err)
			}
			var out int64
			var dst []byte
			b.SetBytes(raw)
			b.ReportAllocs()
			for b.Loop() {
				out = 0
				for _, r := range recs {
					dst = e.EncodeAll(r, dst[:0])
					out += int64(len(dst))
				}
			}
			b.ReportMetric(float64(raw)/float64(out), "ratio")
			b.ReportMetric(float64(b.Elapsed().Nanoseconds())/float64(b.N*len(recs)), "ns/record")
		})
	}
}
