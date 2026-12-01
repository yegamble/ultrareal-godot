package store

import (
	"math/bits"

	"ultrareal/core/world"
)

// loc locates the newest committed record of a (chunk, kind).
type loc struct {
	off   uint64
	file  uint32
	size  uint32 // header + payload bytes
	raw   uint32 // decoded length
	kind  Kind
	codec uint8
	bad   bool // known corrupt (found by a recovery scan)
}

// kindSet is a bitset of kinds (kinds are limited to 0..MaxKind).
type kindSet uint64

func (s *kindSet) add(k Kind)          { *s |= 1 << k }
func (s *kindSet) remove(k Kind)       { *s &^= 1 << k }
func (s kindSet) empty() bool          { return s == 0 }
func (s kindSet) contains(k Kind) bool { return s&(1<<k) != 0 }

// list returns the kinds in ascending order.
func (s kindSet) list() []Kind {
	out := make([]Kind, 0, bits.OnesCount64(uint64(s)))
	for w := uint64(s); w != 0; w &= w - 1 {
		out = append(out, Kind(bits.TrailingZeros64(w)))
	}
	return out
}

// index is the in-memory record index of a view. Neither map holds
// pointers, so the garbage collector never scans them, and no allocation
// happens per chunk or per record beyond the maps' own storage.
type index struct {
	recs   map[recKey]loc
	chunks map[world.ChunkCoord]kindSet
}

func newIndex(hint int) *index {
	return &index{recs: make(map[recKey]loc, hint), chunks: make(map[world.ChunkCoord]kindSet, hint/2)}
}

func (ix *index) lookup(c world.ChunkCoord, k Kind) (loc, bool) {
	l, ok := ix.recs[recKey{c, k}]
	return l, ok
}

func (ix *index) has(c world.ChunkCoord, k Kind) bool {
	_, ok := ix.recs[recKey{c, k}]
	return ok
}

func (ix *index) hasChunk(c world.ChunkCoord) bool {
	_, ok := ix.chunks[c]
	return ok
}

func (ix *index) kinds(c world.ChunkCoord) []Kind { return ix.chunks[c].list() }

// apply applies one index entry of data file id.
func (ix *index) apply(id uint32, e indexEntry) {
	switch e.op {
	case opDelChunk:
		ks, ok := ix.chunks[e.c]
		if !ok {
			return
		}
		for _, k := range ks.list() {
			delete(ix.recs, recKey{e.c, k})
		}
		delete(ix.chunks, e.c)
	case opDelete:
		k := Kind(e.kind)
		ks, ok := ix.chunks[e.c]
		if !ok || !ks.contains(k) {
			return
		}
		delete(ix.recs, recKey{e.c, k})
		ks.remove(k)
		if ks.empty() {
			delete(ix.chunks, e.c)
		} else {
			ix.chunks[e.c] = ks
		}
	case opPut:
		k := Kind(e.kind)
		ix.recs[recKey{e.c, k}] = loc{off: e.off, file: id, size: uint32(e.size()), raw: e.rawLen,
			kind: k, codec: e.codec, bad: e.bad}
		ks := ix.chunks[e.c]
		ks.add(k)
		ix.chunks[e.c] = ks
	}
}
