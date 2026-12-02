package proto

import (
	"errors"
	"fmt"
	"math"
)

// ChunkData section tags.
const (
	SecTerrain    uint16 = 1
	SecMesh       uint16 = 2
	SecBuildings  uint16 = 3
	SecVegetation uint16 = 4
	SecProps      uint16 = 5
	SecPoints     uint16 = 6
	SecDebris     uint16 = 7
)

// ChunkData (0x90) carries a chunk's content. A nil section pointer means the
// section is absent (the client keeps what it has); a present section with
// no entries clears it. Meshes is repeatable: each entry is one MESH section,
// and if any MESH section is present the client replaces all meshes.
type ChunkData struct {
	CX      int32  `json:"cx"`
	CZ      int32  `json:"cz"`
	LOD     uint8  `json:"lod"`
	Detail  uint8  `json:"detail"`
	Version uint32 `json:"version"`

	Terrain    *Terrain    `json:"terrain,omitempty"`
	Meshes     []Mesh      `json:"meshes,omitempty"`
	Buildings  *Buildings  `json:"buildings,omitempty"`
	Vegetation *Vegetation `json:"vegetation,omitempty"`
	Props      *Props      `json:"props,omitempty"`
	Points     *Points     `json:"points,omitempty"`
	Debris     *Debris     `json:"debris,omitempty"`
	Water      *Water      `json:"water,omitempty"`
	Moving     *Moving     `json:"moving,omitempty"`
}

// Terrain is section 1. Arrays are row-major (z outer, x inner), N*N samples.
type Terrain struct {
	N          uint16    `json:"n"`
	Heights    []float32 `json:"heights"`
	Normals    []int8    `json:"normals"` // snorm8 xyz, N*N*3
	Splat      U8s       `json:"splat"`   // grass, soil, rock, sand; N*N*4
	Aux        U8s       `json:"aux"`     // N*N
	WaterLevel F32       `json:"water_level"`
}

// Mesh flags.
const (
	MeshHasUV      uint16 = 1
	MeshHasColor   uint16 = 2
	MeshCollidable uint16 = 4
)

// Mesh is section 2. Positions are chunk-local. vcount = len(Pos)/3.
type Mesh struct {
	Material uint16    `json:"material"`
	Flags    uint16    `json:"flags"`
	Pos      []float32 `json:"pos"`
	Nrm      []float32 `json:"nrm"`
	UV       []float32 `json:"uv,omitempty"`  // present iff Flags&MeshHasUV
	Col      U8s       `json:"col,omitempty"` // present iff Flags&MeshHasColor
	Idx      []uint32  `json:"idx"`
}

// Buildings is section 3.
type Buildings struct {
	Buildings []Building `json:"buildings"`
}

// Building is one entry of the BUILDINGS section.
type Building struct {
	ID         uint64      `json:"id,string"`
	Origin     [3]float64  `json:"origin"`
	Yaw        float32     `json:"yaw"`
	Style      uint16      `json:"style"`
	Floors     uint8       `json:"floors"`
	Flags      uint8       `json:"flags"`
	Components []Component `json:"components"`
	Links      [][2]uint32 `json:"links"`
}

// Component flags (BUILDINGS section).
const (
	CompLoadBearing   uint8 = 1
	CompInterior      uint8 = 2
	CompOpeningParent uint8 = 4
	CompOpen          uint8 = 8 // door (kind 7) left open (DoorState)
)

// Component is one building component (building-local box).
type Component struct {
	Kind     uint8      `json:"kind"`
	Material uint8      `json:"material"`
	State    uint8      `json:"state"`
	Flags    uint8      `json:"flags"`
	Pos      [3]float32 `json:"pos"`
	Yaw      float32    `json:"yaw"`
	Size     [3]float32 `json:"size"`
	Health   float32    `json:"health"`
	MassKg   float32    `json:"mass_kg"`
}

// Vegetation is section 4.
type Vegetation struct {
	Plants []Plant `json:"plants"`
}

// Plant is one vegetation instance (chunk-local position).
type Plant struct {
	Species uint16     `json:"species"`
	State   uint8      `json:"state"`
	Pos     [3]float32 `json:"pos"`
	Yaw     float32    `json:"yaw"`
	Scale   float32    `json:"scale"`
}

// Props is section 5.
type Props struct {
	Props []Prop `json:"props"`
}

// Prop is a free physical object with its authoritative world pose.
type Prop struct {
	ID    uint64     `json:"id,string"`
	Kind  uint16     `json:"kind"`
	Flags uint16     `json:"flags"`
	Pos   [3]float64 `json:"pos"`
	Rot   [4]float32 `json:"rot"`
}

// Points is section 6 (streetlights and other point features).
type Points struct {
	Points []Point `json:"points"`
}

// Point is a point feature (chunk-local position).
type Point struct {
	Kind uint16     `json:"kind"`
	Pos  [3]float32 `json:"pos"`
	Yaw  float32    `json:"yaw"`
}

// Debris is section 7: exact world resting poses of detached building
// components (BUILDINGS state 2) that Godot reported with DebrisSettled.
type Debris struct {
	Pieces []DebrisPiece `json:"pieces"`
}

// DebrisPiece is the settled pose of one detached component.
type DebrisPiece struct {
	Building  uint64     `json:"building,string"`
	Component uint32     `json:"component"`
	Pos       [3]float64 `json:"pos"` // world position of the component centre
	Rot       [4]float32 `json:"rot"` // world rotation quaternion x, y, z, w
}

const (
	debrisSize    = 8 + 4 + 24 + 16
	componentSize = 4 + 12 + 4 + 12 + 4 + 4
	buildingMin   = 8 + 24 + 4 + 2 + 1 + 1 + 4 + 4
	plantSize     = 2 + 1 + 1 + 12 + 4 + 4
	propSize      = 8 + 2 + 2 + 24 + 16
	pointSize     = 2 + 12 + 4
)

// MsgType implements Message.
func (*ChunkData) MsgType() Type { return TypeChunkData }

// TerrainSamples returns the samples per side for a LOD (65, 33, 17, 9).
func TerrainSamples(lod uint8) int { return 64>>lod + 1 }

// Validate checks internal consistency (array lengths vs counts).
func (m *ChunkData) Validate() error {
	var errs []error
	if t := m.Terrain; t != nil {
		n := int(t.N)
		if n < 2 {
			errs = append(errs, fmt.Errorf("terrain n=%d", n))
		}
		if len(t.Heights) != n*n || len(t.Normals) != 3*n*n || len(t.Splat) != 4*n*n || len(t.Aux) != n*n {
			errs = append(errs, fmt.Errorf("terrain arrays do not match n=%d", n))
		}
	}
	for i, ms := range m.Meshes {
		v := len(ms.Pos) / 3
		if len(ms.Pos)%3 != 0 || len(ms.Nrm) != 3*v ||
			(ms.Flags&MeshHasUV != 0) != (len(ms.UV) > 0) || (ms.Flags&MeshHasUV != 0 && len(ms.UV) != 2*v) ||
			(ms.Flags&MeshHasColor != 0) != (len(ms.Col) > 0) || (ms.Flags&MeshHasColor != 0 && len(ms.Col) != 4*v) {
			errs = append(errs, fmt.Errorf("mesh %d arrays inconsistent", i))
		}
		for _, ix := range ms.Idx {
			if int(ix) >= v {
				errs = append(errs, fmt.Errorf("mesh %d index %d out of range", i, ix))
				break
			}
		}
	}
	if w := m.Water; w != nil {
		if err := w.validate(); err != nil {
			errs = append(errs, err)
		} else if w.N != 0 && m.Terrain != nil && m.Terrain.N != w.N {
			errs = append(errs, fmt.Errorf("water n=%d differs from terrain n=%d", w.N, m.Terrain.N))
		}
	}
	if m.Buildings != nil {
		for i, b := range m.Buildings.Buildings {
			for _, l := range b.Links {
				if int(l[0]) >= len(b.Components) || int(l[1]) >= len(b.Components) {
					errs = append(errs, fmt.Errorf("building %d link %v out of range", i, l))
					break
				}
			}
		}
	}
	return errors.Join(errs...)
}

// AppendPayload implements Message. Array lengths are taken from the counts
// (Terrain.N, len(Mesh.Pos)/3); short arrays are zero-padded so the output is
// always well-formed. Use Validate to detect such inconsistencies.
func (m *ChunkData) AppendPayload(d []byte) []byte {
	d = appendI32(d, m.CX)
	d = appendI32(d, m.CZ)
	d = appendU8(d, m.LOD)
	d = appendU8(d, m.Detail)
	d = appendU32(d, m.Version)
	nsec := len(m.Meshes)
	for _, present := range [...]bool{m.Terrain != nil, m.Buildings != nil, m.Vegetation != nil, m.Props != nil, m.Points != nil, m.Debris != nil, m.Water != nil, m.Moving != nil} {
		if present {
			nsec++
		}
	}
	d = appendU16(d, uint16(nsec))
	var at int
	if t := m.Terrain; t != nil {
		d, at = beginSection(d, SecTerrain)
		d = t.appendTo(d)
		d = endSection(d, at)
	}
	for i := range m.Meshes {
		d, at = beginSection(d, SecMesh)
		d = m.Meshes[i].appendTo(d)
		d = endSection(d, at)
	}
	if b := m.Buildings; b != nil {
		d, at = beginSection(d, SecBuildings)
		d = b.appendTo(d)
		d = endSection(d, at)
	}
	if v := m.Vegetation; v != nil {
		d, at = beginSection(d, SecVegetation)
		d = appendU32(d, uint32(len(v.Plants)))
		for _, p := range v.Plants {
			d = appendU16(d, p.Species)
			d = appendU8(d, p.State)
			d = appendU8(d, 0)
			d = appendF32s(d, p.Pos[:])
			d = appendF32(d, p.Yaw)
			d = appendF32(d, p.Scale)
		}
		d = endSection(d, at)
	}
	if p := m.Props; p != nil {
		d, at = beginSection(d, SecProps)
		d = appendU32(d, uint32(len(p.Props)))
		for i := range p.Props {
			pr := &p.Props[i]
			d = appendU64(d, pr.ID)
			d = appendU16(d, pr.Kind)
			d = appendU16(d, pr.Flags)
			d = appendPos(d, pr.Pos)
			d = appendQuat(d, pr.Rot)
		}
		d = endSection(d, at)
	}
	if p := m.Points; p != nil {
		d, at = beginSection(d, SecPoints)
		d = appendU32(d, uint32(len(p.Points)))
		for _, pt := range p.Points {
			d = appendU16(d, pt.Kind)
			d = appendF32s(d, pt.Pos[:])
			d = appendF32(d, pt.Yaw)
		}
		d = endSection(d, at)
	}
	if db := m.Debris; db != nil {
		d, at = beginSection(d, SecDebris)
		d = appendU32(d, uint32(len(db.Pieces)))
		for i := range db.Pieces {
			pc := &db.Pieces[i]
			d = appendU64(d, pc.Building)
			d = appendU32(d, pc.Component)
			d = appendPos(d, pc.Pos)
			d = appendQuat(d, pc.Rot)
		}
		d = endSection(d, at)
	}
	if w := m.Water; w != nil {
		d, at = beginSection(d, SecWater)
		d = w.appendTo(d)
		d = endSection(d, at)
	}
	if mv := m.Moving; mv != nil {
		d, at = beginSection(d, SecMoving)
		d = appendU32(d, uint32(len(mv.Pieces)))
		for i := range mv.Pieces {
			d = mv.Pieces[i].appendTo(d)
		}
		d = endSection(d, at)
	}
	return d
}

func beginSection(d []byte, tag uint16) ([]byte, int) {
	d = appendU16(d, tag)
	at := len(d)
	return appendU32(d, 0), at
}

func endSection(d []byte, at int) []byte {
	le.PutUint32(d[at:], uint32(len(d)-at-4))
	return d
}

func (t *Terrain) appendTo(d []byte) []byte {
	n := int(t.N)
	nn := n * n
	d = appendU16(d, t.N)
	d = appendF32sN(d, t.Heights, nn)
	d = appendI8sN(d, t.Normals, 3*nn)
	d = appendBytesN(d, t.Splat, 4*nn)
	d = appendBytesN(d, t.Aux, nn)
	return appendF32(d, float32(t.WaterLevel))
}

func (ms *Mesh) appendTo(d []byte) []byte {
	v := len(ms.Pos) / 3
	d = appendU16(d, ms.Material)
	d = appendU16(d, ms.Flags)
	d = appendU32(d, uint32(v))
	d = appendU32(d, uint32(len(ms.Idx)))
	d = appendF32s(d, ms.Pos[:3*v])
	d = appendF32sN(d, ms.Nrm, 3*v)
	if ms.Flags&MeshHasUV != 0 {
		d = appendF32sN(d, ms.UV, 2*v)
	}
	if ms.Flags&MeshHasColor != 0 {
		d = appendBytesN(d, ms.Col, 4*v)
	}
	return appendU32sN(d, ms.Idx, len(ms.Idx))
}

func (b *Buildings) appendTo(d []byte) []byte {
	d = appendU32(d, uint32(len(b.Buildings)))
	for i := range b.Buildings {
		bl := &b.Buildings[i]
		d = appendU64(d, bl.ID)
		d = appendPos(d, bl.Origin)
		d = appendF32(d, bl.Yaw)
		d = appendU16(d, bl.Style)
		d = appendU8(d, bl.Floors)
		d = appendU8(d, bl.Flags)
		d = appendU32(d, uint32(len(bl.Components)))
		for j := range bl.Components {
			c := &bl.Components[j]
			d = append(d, c.Kind, c.Material, c.State, c.Flags)
			d = appendF32s(d, c.Pos[:])
			d = appendF32(d, c.Yaw)
			d = appendF32s(d, c.Size[:])
			d = appendF32(d, c.Health)
			d = appendF32(d, c.MassKg)
		}
		d = appendU32(d, uint32(len(bl.Links)))
		for _, l := range bl.Links {
			d = appendU32(appendU32(d, l[0]), l[1])
		}
	}
	return d
}

// DecodePayload implements Message. Unknown section tags are skipped.
func (m *ChunkData) DecodePayload(p []byte) error {
	r := rd{b: p}
	*m = ChunkData{CX: r.i32(), CZ: r.i32(), LOD: r.u8(), Detail: r.u8(), Version: r.u32()}
	nsec := r.count(uint32(r.u16()), 6)
	for i := 0; i < nsec && r.err == nil; i++ {
		tag := r.u16()
		ln := r.u32()
		if r.err == nil && uint64(ln) > uint64(len(r.b)) {
			return fmt.Errorf("%w: section %d length %d exceeds %d", ErrMalformed, tag, ln, len(r.b))
		}
		body := r.need(int(ln))
		if r.err != nil {
			break
		}
		s := rd{b: body}
		switch tag {
		case SecTerrain:
			m.Terrain = &Terrain{}
			m.Terrain.decode(&s)
		case SecMesh:
			var ms Mesh
			ms.decode(&s)
			m.Meshes = append(m.Meshes, ms)
		case SecBuildings:
			m.Buildings = &Buildings{}
			m.Buildings.decode(&s)
		case SecVegetation:
			v := &Vegetation{}
			n := s.count(s.u32(), plantSize)
			v.Plants = make([]Plant, 0, n)
			for j := 0; j < n; j++ {
				pl := Plant{Species: s.u16(), State: s.u8()}
				s.u8()
				pl.Pos = [3]float32{s.f32(), s.f32(), s.f32()}
				pl.Yaw, pl.Scale = s.f32(), s.f32()
				v.Plants = append(v.Plants, pl)
			}
			m.Vegetation = v
		case SecProps:
			pr := &Props{}
			n := s.count(s.u32(), propSize)
			pr.Props = make([]Prop, 0, n)
			for j := 0; j < n; j++ {
				pr.Props = append(pr.Props, Prop{ID: s.u64(), Kind: s.u16(), Flags: s.u16(), Pos: s.pos(), Rot: s.quat()})
			}
			m.Props = pr
		case SecPoints:
			pt := &Points{}
			n := s.count(s.u32(), pointSize)
			pt.Points = make([]Point, 0, n)
			for j := 0; j < n; j++ {
				pt.Points = append(pt.Points, Point{Kind: s.u16(), Pos: [3]float32{s.f32(), s.f32(), s.f32()}, Yaw: s.f32()})
			}
			m.Points = pt
		case SecDebris:
			db := &Debris{}
			n := s.count(s.u32(), debrisSize)
			db.Pieces = make([]DebrisPiece, 0, n)
			for j := 0; j < n; j++ {
				db.Pieces = append(db.Pieces, DebrisPiece{Building: s.u64(), Component: s.u32(), Pos: s.pos(), Rot: s.quat()})
			}
			m.Debris = db
		case SecWater:
			m.Water = &Water{}
			m.Water.decode(&s)
		case SecMoving:
			m.Moving = &Moving{}
			m.Moving.decode(&s)
		default:
			continue // unknown section: skip (forward compatibility)
		}
		if s.err != nil {
			return fmt.Errorf("section %d: %w", tag, s.err)
		}
	}
	return r.err
}

func (t *Terrain) decode(r *rd) {
	t.N = r.u16()
	n := int(t.N)
	nn := r.count(uint32(n*n), 4+3+4+1)
	if r.err != nil {
		return
	}
	t.Heights = r.f32s(nil, nn)
	t.Normals = r.i8s(nil, 3*nn)
	t.Splat = r.bytes(nil, 4*nn)
	t.Aux = r.bytes(nil, nn)
	t.WaterLevel = F32(r.f32())
}

func (ms *Mesh) decode(r *rd) {
	ms.Material, ms.Flags = r.u16(), r.u16()
	vc, ic := r.u32(), r.u32()
	per := 24
	if ms.Flags&MeshHasUV != 0 {
		per += 8
	}
	if ms.Flags&MeshHasColor != 0 {
		per += 4
	}
	v := r.count(vc, per)
	if r.err == nil && uint64(v)*uint64(per)+uint64(ic)*4 > uint64(len(r.b)) {
		r.err = fmt.Errorf("%w: mesh counts exceed section", ErrMalformed)
		return
	}
	ms.Pos = r.f32s(nil, 3*v)
	ms.Nrm = r.f32s(nil, 3*v)
	if ms.Flags&MeshHasUV != 0 {
		ms.UV = r.f32s(nil, 2*v)
	}
	if ms.Flags&MeshHasColor != 0 {
		ms.Col = r.bytes(nil, 4*v)
	}
	ms.Idx = r.u32s(nil, int(ic))
}

func (b *Buildings) decode(r *rd) {
	n := r.count(r.u32(), buildingMin)
	b.Buildings = make([]Building, 0, n)
	for i := 0; i < n && r.err == nil; i++ {
		bl := Building{ID: r.u64(), Origin: r.pos(), Yaw: r.f32(), Style: r.u16(), Floors: r.u8(), Flags: r.u8()}
		nc := r.count(r.u32(), componentSize)
		bl.Components = make([]Component, 0, nc)
		for j := 0; j < nc; j++ {
			c := Component{Kind: r.u8(), Material: r.u8(), State: r.u8(), Flags: r.u8()}
			c.Pos = [3]float32{r.f32(), r.f32(), r.f32()}
			c.Yaw = r.f32()
			c.Size = [3]float32{r.f32(), r.f32(), r.f32()}
			c.Health, c.MassKg = r.f32(), r.f32()
			bl.Components = append(bl.Components, c)
		}
		nl := r.count(r.u32(), 8)
		bl.Links = make([][2]uint32, 0, nl)
		for j := 0; j < nl; j++ {
			bl.Links = append(bl.Links, [2]uint32{r.u32(), r.u32()})
		}
		b.Buildings = append(b.Buildings, bl)
	}
}

// NoWater returns the terrain water level meaning "no standing water" (NaN).
func NoWater() F32 { return F32(math.NaN()) }

// FlagPartial is the frame flag (Frame.Flags bit 0) of a ChunkData that
// updates a chunk the client already holds: it carries only the sections
// whose content changed, at the LOD and detail of the previous frame of
// that chunk. Frames without it are complete.
const FlagPartial uint16 = 1

// AppendMessageFlags appends a complete frame carrying m with the given
// frame flags.
func AppendMessageFlags(dst []byte, req uint32, flags uint16, m Message) []byte {
	start := len(dst)
	dst = AppendMessage(dst, req, m)
	dst[start+6] = byte(flags)
	dst[start+7] = byte(flags >> 8)
	return dst
}

// MergeChunk applies an update to a chunk as a client does: sections
// present in upd replace those of old (any MESH replaces all meshes),
// absent ones are kept, except that DEBRIS and MOVING belong to BUILDINGS
// (BUILDINGS without DEBRIS means no settled debris, without MOVING none in
// flight); position, LOD, detail and
// version come from upd.
// The result shares section data with both inputs.
func MergeChunk(old, upd *ChunkData) *ChunkData {
	m := *old
	m.CX, m.CZ, m.LOD, m.Detail, m.Version = upd.CX, upd.CZ, upd.LOD, upd.Detail, upd.Version
	if upd.Terrain != nil {
		m.Terrain = upd.Terrain
	}
	if len(upd.Meshes) > 0 {
		m.Meshes = upd.Meshes
	}
	if upd.Buildings != nil {
		m.Buildings = upd.Buildings
		m.Debris = upd.Debris
		m.Moving = upd.Moving
	}
	if upd.Vegetation != nil {
		m.Vegetation = upd.Vegetation
	}
	if upd.Props != nil {
		m.Props = upd.Props
	}
	if upd.Points != nil {
		m.Points = upd.Points
	}
	if upd.Debris != nil {
		m.Debris = upd.Debris
	}
	if upd.Water != nil {
		m.Water = upd.Water
	}
	if upd.Moving != nil {
		m.Moving = upd.Moving
	}
	return &m
}

// SectionTags lists the tags of the sections present in c (MESH once).
func (c *ChunkData) SectionTags() []uint16 {
	var t []uint16
	if c.Terrain != nil {
		t = append(t, SecTerrain)
	}
	if len(c.Meshes) > 0 {
		t = append(t, SecMesh)
	}
	if c.Buildings != nil {
		t = append(t, SecBuildings)
	}
	if c.Vegetation != nil {
		t = append(t, SecVegetation)
	}
	if c.Props != nil {
		t = append(t, SecProps)
	}
	if c.Points != nil {
		t = append(t, SecPoints)
	}
	if c.Debris != nil {
		t = append(t, SecDebris)
	}
	if c.Water != nil {
		t = append(t, SecWater)
	}
	if c.Moving != nil {
		t = append(t, SecMoving)
	}
	return t
}
