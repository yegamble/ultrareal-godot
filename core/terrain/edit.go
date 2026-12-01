package terrain

import (
	"errors"
	"math"

	"ultrareal/core/world"
)

// EditMargin is how far outside a chunk an edit still matters to it: tiles
// read one extra sample ring (up to 8 m at LOD 3) for normals.
const EditMargin = 8.0

// MaxEditRadius bounds a single brush (keeps one edit to a bounded number of
// chunks).
const MaxEditRadius = 256.0

// Edit is a terrain height brush: Delta meters at the centre with a smooth
// (1 - (d/r)^2)^2 falloff to zero at Radius. Negative Delta digs.
type Edit struct {
	X, Y, Z float64
	Radius  float32
	Delta   float32
}

// Validate rejects non-finite or out-of-range edits.
func (e Edit) Validate() error {
	for _, v := range []float64{e.X, e.Y, e.Z, float64(e.Radius), float64(e.Delta)} {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			return errors.New("terrain edit: non-finite value")
		}
	}
	if e.Radius <= 0 || e.Radius > MaxEditRadius {
		return errors.New("terrain edit: radius out of range (0, 256]")
	}
	if math.Abs(float64(e.Delta)) > 1000 {
		return errors.New("terrain edit: |delta| > 1000 m")
	}
	return nil
}

// At returns the height contribution of e at (x, z); exactly 0 outside the
// radius, so edits outside a sample never change it (bit-exact edges).
func (e *Edit) At(x, z float64) float64 {
	r := float64(e.Radius)
	dx, dz := x-e.X, z-e.Z
	t := (dx*dx + dz*dz) / (r * r)
	if t >= 1 {
		return 0
	}
	w := 1 - t
	return float64(e.Delta) * w * w
}

// AppendChunks appends every chunk whose area extended by EditMargin
// intersects the brush, in row-major order.
func (e Edit) AppendChunks(dst []world.ChunkCoord) []world.ChunkCoord {
	r := float64(e.Radius) + EditMargin
	c0 := world.ChunkOf(e.X-r, e.Z-r)
	c1 := world.ChunkOf(e.X+r, e.Z+r)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			c := world.ChunkCoord{X: cx, Z: cz}
			if e.touches(c) {
				dst = append(dst, c)
			}
		}
	}
	return dst
}

// touches reports whether the brush circle intersects chunk c grown by
// EditMargin.
func (e Edit) touches(c world.ChunkCoord) bool {
	x0, z0 := c.Origin()
	x0 -= EditMargin
	z0 -= EditMargin
	x1, z1 := x0+world.ChunkSizeM+2*EditMargin, z0+world.ChunkSizeM+2*EditMargin
	nx := clamp(e.X, x0, x1)
	nz := clamp(e.Z, z0, z1)
	dx, dz := e.X-nx, e.Z-nz
	r := float64(e.Radius)
	return dx*dx+dz*dz < r*r
}
