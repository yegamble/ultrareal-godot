package proto

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strconv"
	"unicode/utf8"
)

// MaxStr is the longest string (in bytes) a `str` field can carry.
const MaxStr = math.MaxUint16

var le = binary.LittleEndian

func appendU8(d []byte, v uint8) []byte    { return append(d, v) }
func appendU16(d []byte, v uint16) []byte  { return le.AppendUint16(d, v) }
func appendU32(d []byte, v uint32) []byte  { return le.AppendUint32(d, v) }
func appendU64(d []byte, v uint64) []byte  { return le.AppendUint64(d, v) }
func appendI32(d []byte, v int32) []byte   { return le.AppendUint32(d, uint32(v)) }
func appendF32(d []byte, v float32) []byte { return le.AppendUint32(d, math.Float32bits(v)) }
func appendF64(d []byte, v float64) []byte { return le.AppendUint64(d, math.Float64bits(v)) }
func appendBool(d []byte, v bool) []byte {
	if v {
		return append(d, 1)
	}
	return append(d, 0)
}

// appendStr writes a u16-prefixed string. Strings longer than MaxStr are
// truncated at a UTF-8 boundary; callers producing large strings (JSON)
// check FitsStr first.
func appendStr(d []byte, s string) []byte {
	if len(s) > MaxStr {
		cut := MaxStr
		for cut > 0 && !utf8.RuneStart(s[cut]) {
			cut--
		}
		s = s[:cut]
	}
	d = le.AppendUint16(d, uint16(len(s)))
	return append(d, s...)
}

// FitsStr reports whether s can be carried by a `str` field untruncated.
func FitsStr(s string) bool { return len(s) <= MaxStr }

// grow extends d by n bytes and returns the extended slice and the offset of
// the new region.
func grow(d []byte, n int) ([]byte, int) {
	off := len(d)
	d = slices.Grow(d, n)
	return d[:off+n], off
}

func appendF32s(d []byte, v []float32) []byte {
	d, off := grow(d, 4*len(v))
	b := d[off:]
	for i, f := range v {
		le.PutUint32(b[4*i:], math.Float32bits(f))
	}
	return d
}

func appendU32s(d []byte, v []uint32) []byte {
	d, off := grow(d, 4*len(v))
	b := d[off:]
	for i, x := range v {
		le.PutUint32(b[4*i:], x)
	}
	return d
}

func appendI8s(d []byte, v []int8) []byte {
	d, off := grow(d, len(v))
	b := d[off:]
	for i, x := range v {
		b[i] = byte(x)
	}
	return d
}

// appendF32sN writes exactly n values from v, zero-padding if v is short.
func appendF32sN(d []byte, v []float32, n int) []byte {
	if len(v) >= n {
		return appendF32s(d, v[:n])
	}
	d = appendF32s(d, v)
	d, off := grow(d, 4*(n-len(v)))
	clear(d[off:])
	return d
}

func appendBytesN(d []byte, v []byte, n int) []byte {
	if len(v) >= n {
		return append(d, v[:n]...)
	}
	d = append(d, v...)
	d, off := grow(d, n-len(v))
	clear(d[off:])
	return d
}

func appendI8sN(d []byte, v []int8, n int) []byte {
	if len(v) >= n {
		return appendI8s(d, v[:n])
	}
	d = appendI8s(d, v)
	d, off := grow(d, n-len(v))
	clear(d[off:])
	return d
}

func appendU32sN(d []byte, v []uint32, n int) []byte {
	if len(v) >= n {
		return appendU32s(d, v[:n])
	}
	d = appendU32s(d, v)
	d, off := grow(d, 4*(n-len(v)))
	clear(d[off:])
	return d
}

// rd is a bounds-checked little-endian reader with a sticky error.
type rd struct {
	b   []byte
	err error
}

func (r *rd) need(n int) []byte {
	if r.err != nil {
		return nil
	}
	if n < 0 || len(r.b) < n {
		r.err = ErrShort
		r.b = nil
		return nil
	}
	p := r.b[:n:n]
	r.b = r.b[n:]
	return p
}

func (r *rd) u8() uint8 {
	if p := r.need(1); p != nil {
		return p[0]
	}
	return 0
}

func (r *rd) bool() bool { return r.u8() != 0 }

func (r *rd) u16() uint16 {
	if p := r.need(2); p != nil {
		return le.Uint16(p)
	}
	return 0
}

func (r *rd) u32() uint32 {
	if p := r.need(4); p != nil {
		return le.Uint32(p)
	}
	return 0
}

func (r *rd) u64() uint64 {
	if p := r.need(8); p != nil {
		return le.Uint64(p)
	}
	return 0
}

func (r *rd) i32() int32   { return int32(r.u32()) }
func (r *rd) f32() float32 { return math.Float32frombits(r.u32()) }
func (r *rd) f64() float64 { return math.Float64frombits(r.u64()) }

func (r *rd) str() string {
	n := int(r.u16())
	if p := r.need(n); p != nil {
		return string(p)
	}
	return ""
}

// count validates that n elements of at least minSize bytes each can still
// be present and returns n as int (0 on error).
func (r *rd) count(n uint32, minSize int) int {
	if r.err != nil {
		return 0
	}
	if minSize > 0 && uint64(n)*uint64(minSize) > uint64(len(r.b)) {
		r.err = fmt.Errorf("%w: count %d exceeds remaining %d bytes", ErrMalformed, n, len(r.b))
		return 0
	}
	return int(n)
}

func (r *rd) f32s(dst []float32, n int) []float32 {
	p := r.need(4 * n)
	if p == nil {
		return dst[:0]
	}
	dst = slices.Grow(dst[:0], n)[:n]
	for i := range dst {
		dst[i] = math.Float32frombits(le.Uint32(p[4*i:]))
	}
	return dst
}

func (r *rd) u32s(dst []uint32, n int) []uint32 {
	p := r.need(4 * n)
	if p == nil {
		return dst[:0]
	}
	dst = slices.Grow(dst[:0], n)[:n]
	for i := range dst {
		dst[i] = le.Uint32(p[4*i:])
	}
	return dst
}

func (r *rd) bytes(dst []byte, n int) []byte {
	p := r.need(n)
	if p == nil {
		return dst[:0]
	}
	return append(dst[:0], p...)
}

func (r *rd) i8s(dst []int8, n int) []int8 {
	p := r.need(n)
	if p == nil {
		return dst[:0]
	}
	dst = slices.Grow(dst[:0], n)[:n]
	for i := range dst {
		dst[i] = int8(p[i])
	}
	return dst
}

// U8s is a byte slice that marshals to JSON as an array of numbers (instead
// of base64), so golden descriptions are readable from any language.
type U8s []uint8

// MarshalJSON implements json.Marshaler.
func (u U8s) MarshalJSON() ([]byte, error) {
	b := make([]byte, 0, 2+4*len(u))
	b = append(b, '[')
	for i, v := range u {
		if i > 0 {
			b = append(b, ',')
		}
		b = strconv.AppendUint(b, uint64(v), 10)
	}
	return append(b, ']'), nil
}

// UnmarshalJSON implements json.Unmarshaler.
func (u *U8s) UnmarshalJSON(b []byte) error {
	var v []uint16
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	out := make(U8s, len(v))
	for i, x := range v {
		if x > 255 {
			return fmt.Errorf("U8s: %d out of range", x)
		}
		out[i] = uint8(x)
	}
	*u = out
	return nil
}

// F32 is a float32 that marshals NaN and infinities to JSON as the strings
// "NaN", "+Inf", "-Inf".
type F32 float32

// MarshalJSON implements json.Marshaler.
func (f F32) MarshalJSON() ([]byte, error) {
	v := float64(f)
	switch {
	case math.IsNaN(v):
		return []byte(`"NaN"`), nil
	case math.IsInf(v, 1):
		return []byte(`"+Inf"`), nil
	case math.IsInf(v, -1):
		return []byte(`"-Inf"`), nil
	}
	return strconv.AppendFloat(nil, v, 'g', -1, 32), nil
}

// UnmarshalJSON implements json.Unmarshaler.
func (f *F32) UnmarshalJSON(b []byte) error {
	switch string(b) {
	case `"NaN"`:
		*f = F32(math.NaN())
		return nil
	case `"+Inf"`:
		*f = F32(math.Inf(1))
		return nil
	case `"-Inf"`:
		*f = F32(math.Inf(-1))
		return nil
	}
	var v float32
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	*f = F32(v)
	return nil
}
