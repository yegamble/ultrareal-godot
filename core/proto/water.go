package proto

import (
	"encoding/json"
	"fmt"
	"math"
)

// SecWater is the WATER section tag (water surfaces of the sea, lakes and
// rivers on the TERRAIN sample grid).
const SecWater uint16 = 8

// Water body kinds (WATER section kind bytes).
const (
	WaterNone  uint8 = 0
	WaterSea   uint8 = 1
	WaterLake  uint8 = 2
	WaterRiver uint8 = 3
)

// Water is section 8: the water surface height at every TERRAIN sample of
// the chunk. N == 0 means the chunk has no water surface at all (Levels and
// Kinds are empty); otherwise N equals the TERRAIN section's n and both
// arrays are row-major (z outer) with N*N entries. A level is NaN (kind 0)
// where no water body exists; elsewhere water is present where the level
// lies above the TERRAIN height of that sample.
type Water struct {
	N      uint16 `json:"n"`
	Levels F32s   `json:"levels"`
	Kinds  U8s    `json:"kinds"`
}

// F32s is a float32 slice whose JSON form writes NaN and infinities as the
// strings "NaN", "+Inf", "-Inf" (like F32).
type F32s []float32

// MarshalJSON implements json.Marshaler.
func (v F32s) MarshalJSON() ([]byte, error) {
	b := make([]byte, 0, 2+6*len(v))
	b = append(b, '[')
	for i, f := range v {
		if i > 0 {
			b = append(b, ',')
		}
		e, _ := F32(f).MarshalJSON()
		b = append(b, e...)
	}
	return append(b, ']'), nil
}

// UnmarshalJSON implements json.Unmarshaler.
func (v *F32s) UnmarshalJSON(b []byte) error {
	var fs []F32
	if err := json.Unmarshal(b, &fs); err != nil {
		return err
	}
	out := make(F32s, len(fs))
	for i, f := range fs {
		out[i] = float32(f)
	}
	*v = out
	return nil
}

func (w *Water) validate() error {
	nn := int(w.N) * int(w.N)
	if w.N == 1 || len(w.Levels) != nn || len(w.Kinds) != nn {
		return fmt.Errorf("water arrays do not match n=%d", w.N)
	}
	for i, k := range w.Kinds {
		if k > WaterRiver || (k == WaterNone) != math.IsNaN(float64(w.Levels[i])) {
			return fmt.Errorf("water sample %d: kind %d with level %v", i, k, w.Levels[i])
		}
	}
	return nil
}

func (w *Water) appendTo(d []byte) []byte {
	nn := int(w.N) * int(w.N)
	d = appendU16(d, w.N)
	d = appendF32sN(d, w.Levels, nn)
	return appendBytesN(d, w.Kinds, nn)
}

func (w *Water) decode(r *rd) {
	w.N = r.u16()
	n := int(w.N)
	nn := r.count(uint32(n*n), 4+1)
	if r.err != nil {
		return
	}
	w.Levels = r.f32s(nil, nn)
	w.Kinds = r.bytes(nil, nn)
}
