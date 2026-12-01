// Package coords converts between the coordinate frames of the simulation:
//
//   - world: float64 meters, Y up, authoritative in the core;
//   - chunk-local: float32 relative to a chunk's minimum corner (cx*64, 0, cz*64),
//     used for bulk geometry on the wire;
//   - origin-local: float32 relative to a floating origin, used by the client
//     so that render/physics coordinates stay small.
//
// The current world is a flat local tangent plane. A later cube-sphere phase
// maps (face, u, v, altitude) onto this plane per face tile; it will add a
// Frame that produces world positions, and every function here keeps working
// on those positions unchanged because nothing assumes the plane is infinite
// or that Y is "altitude above zero".
package coords

import (
	"math"

	"ultrareal/core/world"
)

// Vec3 is a world-space position or offset in meters.
type Vec3 struct{ X, Y, Z float64 }

// Add returns v+o.
func (v Vec3) Add(o Vec3) Vec3 { return Vec3{v.X + o.X, v.Y + o.Y, v.Z + o.Z} }

// Sub returns v-o.
func (v Vec3) Sub(o Vec3) Vec3 { return Vec3{v.X - o.X, v.Y - o.Y, v.Z - o.Z} }

// Len returns the Euclidean length of v.
func (v Vec3) Len() float64 { return math.Sqrt(v.X*v.X + v.Y*v.Y + v.Z*v.Z) }

// HorizDist returns the distance between v and o projected on the XZ plane.
func (v Vec3) HorizDist(o Vec3) float64 { return math.Hypot(v.X-o.X, v.Z-o.Z) }

// Local is a float32 position relative to some origin (chunk or floating).
type Local [3]float32

// ChunkLocal splits a world position into its chunk and the float32 offset
// from that chunk's origin. Y is relative to 0.
func ChunkLocal(p Vec3) (world.ChunkCoord, Local) {
	c := world.ChunkOf(p.X, p.Z)
	ox, oz := c.Origin()
	return c, Local{float32(p.X - ox), float32(p.Y), float32(p.Z - oz)}
}

// FromChunkLocal is the inverse of ChunkLocal.
func FromChunkLocal(c world.ChunkCoord, l Local) Vec3 {
	ox, oz := c.Origin()
	return Vec3{ox + float64(l[0]), float64(l[1]), oz + float64(l[2])}
}

// DefaultRebaseThreshold is the distance from the floating origin beyond
// which the client should rebase. float32 resolution at 2 km is ~0.12 mm.
const DefaultRebaseThreshold = 2048.0

// Origin is a floating origin: world positions are presented to the renderer
// and local physics as float32 offsets from it. The origin always sits on a
// chunk corner (Y = 0), so chunk-local data can be placed with an exact
// integer-meter offset and rebasing never accumulates error.
type Origin struct {
	P         Vec3    // world position of the origin (chunk corner)
	Threshold float64 // rebase when the focus is farther than this (horizontal)
}

// NewOrigin returns an origin at the corner of the chunk containing p.
func NewOrigin(p Vec3, threshold float64) Origin {
	if threshold <= 0 {
		threshold = DefaultRebaseThreshold
	}
	return Origin{P: snap(p), Threshold: threshold}
}

func snap(p Vec3) Vec3 {
	ox, oz := world.ChunkOf(p.X, p.Z).Origin()
	return Vec3{ox, 0, oz}
}

// ToLocal converts a world position to origin-local float32.
// The subtraction happens in float64, so the only error is the final
// rounding to float32, which is relative to the (small) local magnitude.
func (o Origin) ToLocal(p Vec3) Local {
	return Local{float32(p.X - o.P.X), float32(p.Y - o.P.Y), float32(p.Z - o.P.Z)}
}

// ToWorld converts an origin-local position back to world space.
func (o Origin) ToWorld(l Local) Vec3 {
	return Vec3{o.P.X + float64(l[0]), o.P.Y + float64(l[1]), o.P.Z + float64(l[2])}
}

// ChunkOffset returns the float32 offset at which chunk c's local frame is
// placed relative to the origin. Exact for any chunk within 2^24 m.
func (o Origin) ChunkOffset(c world.ChunkCoord) Local {
	ox, oz := c.Origin()
	return Local{float32(ox - o.P.X), float32(-o.P.Y), float32(oz - o.P.Z)}
}

// NeedsRebase reports whether focus is far enough from the origin that the
// client should rebase.
func (o Origin) NeedsRebase(focus Vec3) bool {
	return math.Abs(focus.X-o.P.X) > o.Threshold || math.Abs(focus.Z-o.P.Z) > o.Threshold
}

// Rebase moves the origin to the chunk corner nearest focus and returns the
// shift that must be subtracted from every existing origin-local position
// (newLocal = oldLocal - shift). The shift is a whole number of chunks, so
// it is exact in float32 for any realistic distance.
func (o *Origin) Rebase(focus Vec3) Local {
	n := snap(focus)
	d := n.Sub(o.P)
	o.P = n
	return Local{float32(d.X), float32(d.Y), float32(d.Z)}
}
