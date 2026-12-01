package veg

import (
	"encoding/binary"
	"errors"
	"fmt"
	"slices"
)

// Destroyed is the set of destroyed vegetation indices of one chunk (the
// chunk's vegetation delta). The zero value and nil are empty sets.
type Destroyed struct {
	idx []uint32 // sorted, unique
}

// Has reports whether index i is destroyed. Safe on a nil receiver.
func (d *Destroyed) Has(i uint32) bool {
	if d == nil || len(d.idx) == 0 {
		return false
	}
	_, ok := slices.BinarySearch(d.idx, i)
	return ok
}

// Add marks index i destroyed and reports whether the set changed.
func (d *Destroyed) Add(i uint32) bool {
	k, ok := slices.BinarySearch(d.idx, i)
	if ok {
		return false
	}
	d.idx = slices.Insert(d.idx, k, i)
	return true
}

// Len returns the number of destroyed plants.
func (d *Destroyed) Len() int {
	if d == nil {
		return 0
	}
	return len(d.idx)
}

// Indices returns the destroyed indices in increasing order (read-only).
func (d *Destroyed) Indices() []uint32 {
	if d == nil {
		return nil
	}
	return d.idx
}

// Encoding: u8 version (1), uvarint count, then count uvarint gaps
// (first index, then differences to the previous index).
const destroyedVersion = 1

// MarshalBinary encodes the set (store blob format of LayerVegetation).
func (d *Destroyed) MarshalBinary() ([]byte, error) {
	b := make([]byte, 0, 2+2*d.Len())
	b = append(b, destroyedVersion)
	b = binary.AppendUvarint(b, uint64(d.Len()))
	prev := uint32(0)
	for k, i := range d.Indices() {
		gap := i - prev
		if k == 0 {
			gap = i
		}
		b = binary.AppendUvarint(b, uint64(gap))
		prev = i
	}
	return b, nil
}

// maxPlantsPerChunk bounds decoded sets (a chunk holds at most a few
// thousand plants).
const maxPlantsPerChunk = 1 << 16

// UnmarshalBinary decodes and validates a set written by MarshalBinary.
func (d *Destroyed) UnmarshalBinary(b []byte) error {
	if len(b) == 0 || b[0] != destroyedVersion {
		return errors.New("veg: destroyed set: bad version")
	}
	b = b[1:]
	n, k := binary.Uvarint(b)
	if k <= 0 || n > maxPlantsPerChunk {
		return errors.New("veg: destroyed set: bad count")
	}
	b = b[k:]
	idx := make([]uint32, 0, n)
	prev := uint64(0)
	for j := uint64(0); j < n; j++ {
		gap, k := binary.Uvarint(b)
		if k <= 0 {
			return fmt.Errorf("veg: destroyed set: truncated at %d", j)
		}
		b = b[k:]
		v := gap
		if j > 0 {
			if gap == 0 {
				return errors.New("veg: destroyed set: not strictly increasing")
			}
			v = prev + gap
		}
		if v >= maxPlantsPerChunk {
			return errors.New("veg: destroyed set: index out of range")
		}
		idx = append(idx, uint32(v))
		prev = v
	}
	if len(b) != 0 {
		return errors.New("veg: destroyed set: trailing bytes")
	}
	d.idx = idx
	return nil
}
