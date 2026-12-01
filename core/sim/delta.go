package sim

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"

	"ultrareal/core/terrain"
)

// chunkDelta is the engine's per-chunk state relative to the generated
// world: the content version, the terrain edits touching the chunk (in
// global application order) and the destroyed vegetation instances.
type chunkDelta struct {
	version uint32
	edits   []terrain.Edit
	veg     []uint32 // sorted indices of destroyed vegetation instances
	touched bool     // differs from the generated world (any layer); false after a reset
}

const deltaFormat = 1

const editSize = 3*8 + 4 + 4

// encode serializes d (layout: u8 format, u32 version, u32 n, n x edit).
func (d *chunkDelta) encode() []byte {
	b := make([]byte, 0, 9+editSize*len(d.edits))
	b = append(b, deltaFormat)
	b = binary.LittleEndian.AppendUint32(b, d.version)
	b = binary.LittleEndian.AppendUint32(b, uint32(len(d.edits)))
	for _, e := range d.edits {
		b = binary.LittleEndian.AppendUint64(b, math.Float64bits(e.X))
		b = binary.LittleEndian.AppendUint64(b, math.Float64bits(e.Y))
		b = binary.LittleEndian.AppendUint64(b, math.Float64bits(e.Z))
		b = binary.LittleEndian.AppendUint32(b, math.Float32bits(e.Radius))
		b = binary.LittleEndian.AppendUint32(b, math.Float32bits(e.Delta))
	}
	return b
}

var errDelta = errors.New("sim: corrupt chunk delta")

func decodeDelta(b []byte) (chunkDelta, error) {
	if len(b) < 9 || b[0] != deltaFormat {
		return chunkDelta{}, errDelta
	}
	d := chunkDelta{version: binary.LittleEndian.Uint32(b[1:])}
	n := binary.LittleEndian.Uint32(b[5:])
	b = b[9:]
	if uint64(n)*editSize != uint64(len(b)) {
		return chunkDelta{}, fmt.Errorf("%w: %d edits in %d bytes", errDelta, n, len(b))
	}
	d.edits = make([]terrain.Edit, n)
	for i := range d.edits {
		p := b[i*editSize:]
		e := terrain.Edit{
			X:      math.Float64frombits(binary.LittleEndian.Uint64(p)),
			Y:      math.Float64frombits(binary.LittleEndian.Uint64(p[8:])),
			Z:      math.Float64frombits(binary.LittleEndian.Uint64(p[16:])),
			Radius: math.Float32frombits(binary.LittleEndian.Uint32(p[24:])),
			Delta:  math.Float32frombits(binary.LittleEndian.Uint32(p[28:])),
		}
		if err := e.Validate(); err != nil {
			return chunkDelta{}, fmt.Errorf("%w: %v", errDelta, err)
		}
		d.edits[i] = e
	}
	return d, nil
}

// Vegetation delta format (store layer LayerVegetation): u8 format (1),
// u32 n, n x u32 destroyed instance index, strictly increasing. The index is
// the instance's position in the chunk's VEGETATION section.
const vegFormat = 1

// maxVegIndex bounds vegetation instance indices accepted from the wire.
const maxVegIndex = 1 << 20

func encodeVeg(v []uint32) []byte {
	b := make([]byte, 0, 5+4*len(v))
	b = append(b, vegFormat)
	b = binary.LittleEndian.AppendUint32(b, uint32(len(v)))
	for _, i := range v {
		b = binary.LittleEndian.AppendUint32(b, i)
	}
	return b
}

func decodeVeg(b []byte) ([]uint32, error) {
	if len(b) < 5 || b[0] != vegFormat {
		return nil, errDelta
	}
	n := binary.LittleEndian.Uint32(b[1:])
	b = b[5:]
	if uint64(n)*4 != uint64(len(b)) {
		return nil, fmt.Errorf("%w: %d vegetation indices in %d bytes", errDelta, n, len(b))
	}
	v := make([]uint32, n)
	for i := range v {
		v[i] = binary.LittleEndian.Uint32(b[4*i:])
		if v[i] >= maxVegIndex || (i > 0 && v[i] <= v[i-1]) {
			return nil, fmt.Errorf("%w: vegetation index %d out of order or range", errDelta, v[i])
		}
	}
	return v, nil
}
