package proto

import (
	"bytes"
	"encoding/json"
	"unicode/utf8"
)

// Overview messages (docs/PROTOCOL.md, "Overview"): a coarse picture of a
// square region of the world for the client's map and distant view.

// Message types.
const (
	TypeGetOverview Type = 0x0D
	TypeOverview    Type = 0x8B
)

// Overview limits.
const (
	OverviewDefaultN = 256  // samples per side when GetOverview.N is 0
	OverviewMaxN     = 1024 // larger requests are clamped
)

// GetOverview (0x0D) asks for an Overview of the square [X0, X0+SizeM] x
// [Z0, Z0+SizeM] sampled N x N. SizeM 0 means the whole bounded world (or
// 4096 m around the settlement / origin of an unbounded one); N 0 means
// OverviewDefaultN, larger than OverviewMaxN is clamped.
type GetOverview struct {
	X0    float64 `json:"x0"`
	Z0    float64 `json:"z0"`
	SizeM float32 `json:"size_m"`
	N     uint16  `json:"n"`
}

// OverviewRoad is a road centreline, positions relative to (X0, Z0).
type OverviewRoad struct {
	Class  uint8     `json:"class"`   // 0 collector, 1 local street
	WidthM float32   `json:"width_m"` // carriageway width
	BulbR  float32   `json:"bulb_r"`  // turning-circle radius at the end (cul-de-sac), 0 = none
	Pts    []float32 `json:"pts"`     // x, z pairs
}

// OverviewBuilding is a building footprint: an oriented rectangle around
// Pos (relative to (X0, Z0)), half extents along its local X and Z, rotated
// by Yaw (radians about +Y, like BUILDINGS).
type OverviewBuilding struct {
	ID     uint64     `json:"id,string"`
	Pos    [2]float32 `json:"pos"`
	Yaw    float32    `json:"yaw"`
	Half   [2]float32 `json:"half"`
	Floors uint8      `json:"floors"`
}

// Overview (0x8B) answers GetOverview. Sample (i, j) lies at world
// (X0 + i*CellM, Z0 + j*CellM), row-major with j outer.
type Overview struct {
	OK        bool               `json:"ok"`
	Error     string             `json:"error"`
	X0        float64            `json:"x0"`
	Z0        float64            `json:"z0"`
	CellM     float32            `json:"cell_m"`
	N         uint16             `json:"n"`
	Heights   []float32          `json:"heights"` // N*N, graded ground without player edits
	Flags     U8s                `json:"flags"`   // N*N, TERRAIN aux layout: bits 0-1 surface, bit 2 water
	Roads     []OverviewRoad     `json:"roads"`
	Buildings []OverviewBuilding `json:"buildings"`
	// GeographyJSON is an optional world-map layer, absent on older cores.
	GeographyJSON string `json:"geography_json,omitempty"`
}

func (*GetOverview) MsgType() Type { return TypeGetOverview }
func (*Overview) MsgType() Type    { return TypeOverview }

func (m *GetOverview) AppendPayload(d []byte) []byte {
	d = appendF64(d, m.X0)
	d = appendF64(d, m.Z0)
	d = appendF32(d, m.SizeM)
	return appendU16(d, m.N)
}

func (m *GetOverview) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.X0, m.Z0, m.SizeM, m.N = r.f64(), r.f64(), r.f32(), r.u16()
	return r.err
}

const (
	overviewRoadMinSize     = 1 + 4 + 4 + 4
	overviewBuildingMinSize = 8 + 4*5 + 1
)

func (m *Overview) AppendPayload(d []byte) []byte {
	d = appendBool(d, m.OK)
	d = appendStr(d, m.Error)
	d = appendF64(d, m.X0)
	d = appendF64(d, m.Z0)
	d = appendF32(d, m.CellM)
	d = appendU16(d, m.N)
	n := int(m.N) * int(m.N)
	d = appendF32sN(d, m.Heights, n)
	d = appendBytesN(d, m.Flags, n)
	d = appendU32(d, uint32(len(m.Roads)))
	for i := range m.Roads {
		rd := &m.Roads[i]
		d = appendU8(d, rd.Class)
		d = appendF32(d, rd.WidthM)
		d = appendF32(d, rd.BulbR)
		np := len(rd.Pts) / 2
		d = appendU32(d, uint32(np))
		d = appendF32sN(d, rd.Pts, 2*np)
	}
	d = appendU32(d, uint32(len(m.Buildings)))
	for i := range m.Buildings {
		b := &m.Buildings[i]
		d = appendU64(d, b.ID)
		d = appendF32(d, b.Pos[0])
		d = appendF32(d, b.Pos[1])
		d = appendF32(d, b.Yaw)
		d = appendF32(d, b.Half[0])
		d = appendF32(d, b.Half[1])
		d = appendU8(d, b.Floors)
	}
	if m.GeographyJSON != "" {
		d = appendStr(d, m.GeographyJSON)
	}
	return d
}

func (m *Overview) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK = r.bool()
	m.Error = r.str()
	m.X0, m.Z0, m.CellM, m.N = r.f64(), r.f64(), r.f32(), r.u16()
	n := r.count(uint32(m.N)*uint32(m.N), 5)
	m.Heights = r.f32s(m.Heights, n)
	m.Flags = r.bytes(m.Flags, n)
	nr := r.count(r.u32(), overviewRoadMinSize)
	m.Roads = m.Roads[:0]
	for i := 0; i < nr && r.err == nil; i++ {
		rd := OverviewRoad{Class: r.u8(), WidthM: r.f32(), BulbR: r.f32()}
		np := r.count(r.u32(), 8)
		rd.Pts = r.f32s(nil, 2*np)
		m.Roads = append(m.Roads, rd)
	}
	nb := r.count(r.u32(), overviewBuildingMinSize)
	m.Buildings = m.Buildings[:0]
	for i := 0; i < nb && r.err == nil; i++ {
		b := OverviewBuilding{ID: r.u64()}
		b.Pos = [2]float32{r.f32(), r.f32()}
		b.Yaw = r.f32()
		b.Half = [2]float32{r.f32(), r.f32()}
		b.Floors = r.u8()
		m.Buildings = append(m.Buildings, b)
	}
	m.GeographyJSON = ""
	if r.err == nil && len(r.b) != 0 {
		s := r.str()
		if r.err != nil {
			return r.err
		}
		raw := []byte(s)
		if !m.OK || len(r.b) != 0 || !utf8.Valid(raw) || !json.Valid(raw) || bytes.TrimSpace(raw)[0] != '{' {
			return ErrMalformed
		}
		m.GeographyJSON = s
	}
	return r.err
}
