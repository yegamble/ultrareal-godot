package proto

import (
	"testing"
)

func lod0Chunk() *ChunkData {
	n := TerrainSamples(0)
	return &ChunkData{CX: 3, CZ: -4, Version: 1, Terrain: terrainSample(n, 0)}
}

// BenchmarkEncodeChunkDataLOD0 measures encoding a full-detail terrain chunk
// (65x65 samples, ~50 KB) into a reused buffer.
func BenchmarkEncodeChunkDataLOD0(b *testing.B) {
	cd := lod0Chunk()
	buf := AppendMessage(nil, 0, cd)
	b.SetBytes(int64(len(buf)))
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		buf = AppendMessage(buf[:0], 0, cd)
	}
}

func BenchmarkDecodeChunkDataLOD0(b *testing.B) {
	buf := AppendMessage(nil, 0, lod0Chunk())
	b.SetBytes(int64(len(buf)))
	b.ReportAllocs()
	var cd ChunkData
	for i := 0; i < b.N; i++ {
		f, _, err := ParseFrame(buf)
		if err != nil {
			b.Fatal(err)
		}
		if err := cd.DecodePayload(f.Payload); err != nil {
			b.Fatal(err)
		}
	}
}

func BenchmarkEncodeSetViewer(b *testing.B) {
	m := &SetViewer{Pos: [3]float64{1, 2, 3}, LoadRadiusM: 512, DetailRadius: 64}
	buf := make([]byte, 0, 64)
	b.ReportAllocs()
	for i := 0; i < b.N; i++ {
		buf = AppendMessage(buf[:0], 0, m)
	}
}
