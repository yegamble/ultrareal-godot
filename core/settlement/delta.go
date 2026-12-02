package settlement

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

// Chunk delta format (store layer sim.LayerSettlement), little-endian, all
// lists strictly increasing by id / index:
//
//	u8  format (3; records written before in-flight debris: 1, or 2 when any building has an open door)
//	u32 nbuildings                     buildings whose origin lies in the chunk and differ from generation
//	  u64 id
//	  u32 n, n x (u32 component, u8 status, f64 damage)      components not intact or with damage
//	  u32 m, m x (u32 component, f64 x,y,z, f32 qx,qy,qz,qw) settled debris poses (world)
//	  format 2, 3: u32 k, k x u32 component                  doors left open
//	  format 3:    u32 f, f x (u32 component, f64 x,y,z, f32 qx,qy,qz,qw,
//	               f32 vx,vy,vz, f32 wx,wy,wz, u8 flags)      debris in flight (DebrisMoving)
//	u32 ngone, ngone x u64 id         generated props of this chunk that are no longer here (moved away or removed)
//	u32 nprops                         props now owned by this chunk that differ from generation
//	  u64 id, u16 kind, u16 flags, f64 x,y,z, f32 qx,qy,qz,qw
//
// Only differences from the generated world are stored, never whole chunks.
//
// A detached component (status 2) has a settled pose, an in-flight record,
// or neither. In a format 3 record "neither" means the client never moved
// it (it was still waiting to fall): it falls from where it was built. In a
// format 1 or 2 record it means the piece was moving when the save was
// taken (or waiting; the old format cannot tell): Layer.load repairs it
// (see repairLegacyDebris).
const (
	deltaFormat       = 1
	deltaFormatDoors  = 2 // adds the open-door list per building
	deltaFormatMoving = 3 // open doors and in-flight debris for every building; written by this core
)

var errDelta = errors.New("settlement: corrupt chunk delta")

// compState is the stored state of one building component.
type compState struct {
	index  uint32
	status uint8
	damage float64
}

// pose is a world position and rotation quaternion (x, y, z, w).
type pose struct {
	Pos [3]float64
	Rot [4]float32
}

type debrisRec struct {
	index uint32
	pose
}

// moving is the last reported state of a detached component in flight.
type moving struct {
	pose
	lin, ang [3]float32 // world linear (m/s) and angular (rad/s) velocity
	flags    uint8      // proto.MovingQuiet
}

type movingRec struct {
	index uint32
	moving
}

type buildingRec struct {
	id     world.EntityID
	comps  []compState
	debris []debrisRec
	open   []uint32 // doors left open, increasing
	moving []movingRec
}

// propEntry is a prop owned by a chunk whose pose (or existence) differs
// from generation.
type propEntry struct {
	ID    world.EntityID
	Kind  uint16
	Flags uint16
	pose
}

// Prop flags (PROPS section).
const (
	flagMoved        uint16 = 1
	flagPlayerPlaced uint16 = 2
)

type chunkRec struct {
	// format is the format the record was decoded from (0: not decoded,
	// encoded as deltaFormatMoving).
	format    uint8
	buildings []buildingRec
	gone      []world.EntityID
	props     []propEntry
}

// legacy reports whether the record was written before in-flight debris
// existed (format 1 or 2).
func (r *chunkRec) legacy() bool { return r.format == deltaFormat || r.format == deltaFormatDoors }

func (r *chunkRec) empty() bool {
	return len(r.buildings) == 0 && len(r.gone) == 0 && len(r.props) == 0
}

const (
	compRecSize   = 4 + 1 + 8
	debrisRecSize = 4 + 24 + 16
	movingRecSize = 4 + 24 + 16 + 12 + 12 + 1
	propRecSize   = 8 + 2 + 2 + 24 + 16
)

func appendPose(b []byte, p pose) []byte {
	for _, v := range p.Pos {
		b = binary.LittleEndian.AppendUint64(b, math.Float64bits(v))
	}
	for _, v := range p.Rot {
		b = binary.LittleEndian.AppendUint32(b, math.Float32bits(v))
	}
	return b
}

// encode appends the record in its format: deltaFormatMoving unless it was
// decoded from a legacy format (round trip; this core never writes those).
func (r chunkRec) encode(b []byte) []byte {
	le := binary.LittleEndian
	format := byte(deltaFormatMoving)
	if r.legacy() {
		format = deltaFormat
		for _, br := range r.buildings {
			if len(br.open) > 0 {
				format = deltaFormatDoors
			}
		}
	}
	b = append(b, format)
	b = le.AppendUint32(b, uint32(len(r.buildings)))
	for _, br := range r.buildings {
		b = le.AppendUint64(b, uint64(br.id))
		b = le.AppendUint32(b, uint32(len(br.comps)))
		for _, c := range br.comps {
			b = le.AppendUint32(b, c.index)
			b = append(b, c.status)
			b = le.AppendUint64(b, math.Float64bits(c.damage))
		}
		b = le.AppendUint32(b, uint32(len(br.debris)))
		for _, d := range br.debris {
			b = le.AppendUint32(b, d.index)
			b = appendPose(b, d.pose)
		}
		if format >= deltaFormatDoors {
			b = le.AppendUint32(b, uint32(len(br.open)))
			for _, c := range br.open {
				b = le.AppendUint32(b, c)
			}
		}
		if format == deltaFormatMoving {
			b = le.AppendUint32(b, uint32(len(br.moving)))
			for _, m := range br.moving {
				b = le.AppendUint32(b, m.index)
				b = appendPose(b, m.pose)
				for _, v := range m.lin {
					b = le.AppendUint32(b, math.Float32bits(v))
				}
				for _, v := range m.ang {
					b = le.AppendUint32(b, math.Float32bits(v))
				}
				b = append(b, m.flags)
			}
		}
	}
	b = le.AppendUint32(b, uint32(len(r.gone)))
	for _, id := range r.gone {
		b = le.AppendUint64(b, uint64(id))
	}
	b = le.AppendUint32(b, uint32(len(r.props)))
	for _, p := range r.props {
		b = le.AppendUint64(b, uint64(p.ID))
		b = le.AppendUint16(b, p.Kind)
		b = le.AppendUint16(b, p.Flags)
		b = appendPose(b, p.pose)
	}
	return b
}

// reader is a bounds-checked little-endian cursor.
type reader struct {
	b   []byte
	err error
}

func (r *reader) need(n int) []byte {
	if r.err != nil {
		return nil
	}
	if n < 0 || len(r.b) < n {
		r.err = fmt.Errorf("%w: truncated", errDelta)
		return nil
	}
	p := r.b[:n]
	r.b = r.b[n:]
	return p
}

func (r *reader) u8() uint8 {
	if p := r.need(1); p != nil {
		return p[0]
	}
	return 0
}

func (r *reader) u16() uint16 {
	if p := r.need(2); p != nil {
		return binary.LittleEndian.Uint16(p)
	}
	return 0
}

func (r *reader) u32() uint32 {
	if p := r.need(4); p != nil {
		return binary.LittleEndian.Uint32(p)
	}
	return 0
}

func (r *reader) u64() uint64 {
	if p := r.need(8); p != nil {
		return binary.LittleEndian.Uint64(p)
	}
	return 0
}

func (r *reader) f64() float64 { return math.Float64frombits(r.u64()) }
func (r *reader) f32() float32 { return math.Float32frombits(r.u32()) }

// count reads a list length and checks it against the bytes left.
func (r *reader) count(elem int) int {
	n := r.u32()
	if r.err == nil && uint64(n)*uint64(elem) > uint64(len(r.b)) {
		r.err = fmt.Errorf("%w: %d entries exceed %d bytes", errDelta, n, len(r.b))
		return 0
	}
	return int(n)
}

func (r *reader) pose() pose {
	var p pose
	for i := range p.Pos {
		p.Pos[i] = r.f64()
	}
	for i := range p.Rot {
		p.Rot[i] = r.f32()
	}
	return p
}

func (r *reader) vec3() [3]float32 { return [3]float32{r.f32(), r.f32(), r.f32()} }

// validMoving checks an in-flight record: a valid pose, finite velocities
// within proto.MaxDebrisSpeed, known flags.
func validMoving(m moving) bool {
	if !finitePose(m.pose) || m.flags&^proto.MovingFlagsMask != 0 {
		return false
	}
	for _, v := range [2][3]float32{m.lin, m.ang} {
		n := 0.0
		for _, c := range v {
			f := float64(c)
			if math.IsNaN(f) || math.IsInf(f, 0) {
				return false
			}
			n += f * f
		}
		if n > proto.MaxDebrisSpeed*proto.MaxDebrisSpeed {
			return false
		}
	}
	return true
}

func finitePose(p pose) bool {
	for _, v := range p.Pos {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			return false
		}
	}
	n := 0.0
	for _, v := range p.Rot {
		f := float64(v)
		if math.IsNaN(f) || math.IsInf(f, 0) {
			return false
		}
		n += f * f
	}
	return n > 0.01 && n < 100
}

// decodeRec parses a chunk delta and checks its structural invariants
// (ordering, finiteness, enum ranges). Semantic checks against the plan are
// done by the caller.
func decodeRec(b []byte) (chunkRec, error) {
	var rec chunkRec
	r := reader{b: b}
	format := r.u8()
	if format != deltaFormat && format != deltaFormatDoors && format != deltaFormatMoving {
		return rec, fmt.Errorf("%w: unknown format", errDelta)
	}
	rec.format = format
	doors := false
	nb := r.count(8 + 4 + 4)
	for i := 0; i < nb && r.err == nil; i++ {
		br := buildingRec{id: world.EntityID(r.u64())}
		if i > 0 && br.id <= rec.buildings[i-1].id {
			return rec, fmt.Errorf("%w: building ids out of order", errDelta)
		}
		nc := r.count(compRecSize)
		for j := 0; j < nc && r.err == nil; j++ {
			c := compState{index: r.u32(), status: r.u8(), damage: r.f64()}
			if (j > 0 && c.index <= br.comps[j-1].index) || c.status > 3 || !(c.damage >= 0 && c.damage <= 1) {
				return rec, fmt.Errorf("%w: component state %+v", errDelta, c)
			}
			br.comps = append(br.comps, c)
		}
		nd := r.count(debrisRecSize)
		for j := 0; j < nd && r.err == nil; j++ {
			d := debrisRec{index: r.u32(), pose: r.pose()}
			if (j > 0 && d.index <= br.debris[j-1].index) || !finitePose(d.pose) {
				return rec, fmt.Errorf("%w: debris %d", errDelta, d.index)
			}
			br.debris = append(br.debris, d)
		}
		if format >= deltaFormatDoors {
			no := r.count(4)
			for j := 0; j < no && r.err == nil; j++ {
				c := r.u32()
				if j > 0 && c <= br.open[j-1] {
					return rec, fmt.Errorf("%w: open doors out of order", errDelta)
				}
				br.open = append(br.open, c)
			}
			doors = doors || no > 0
		}
		if format == deltaFormatMoving {
			nm := r.count(movingRecSize)
			for j := 0; j < nm && r.err == nil; j++ {
				m := movingRec{index: r.u32()}
				m.pose = r.pose()
				m.lin, m.ang, m.flags = r.vec3(), r.vec3(), r.u8()
				if r.err != nil {
					break
				}
				if (j > 0 && m.index <= br.moving[j-1].index) || !validMoving(m.moving) {
					return rec, fmt.Errorf("%w: moving debris %d", errDelta, m.index)
				}
				br.moving = append(br.moving, m)
			}
		}
		rec.buildings = append(rec.buildings, br)
	}
	if format == deltaFormatDoors && !doors && r.err == nil {
		return rec, fmt.Errorf("%w: format 2 without open doors", errDelta) // canonical: that is format 1
	}
	ng := r.count(8)
	for i := 0; i < ng && r.err == nil; i++ {
		id := world.EntityID(r.u64())
		if i > 0 && id <= rec.gone[i-1] {
			return rec, fmt.Errorf("%w: removed prop ids out of order", errDelta)
		}
		rec.gone = append(rec.gone, id)
	}
	np := r.count(propRecSize)
	for i := 0; i < np && r.err == nil; i++ {
		p := propEntry{ID: world.EntityID(r.u64()), Kind: r.u16(), Flags: r.u16(), pose: r.pose()}
		if (i > 0 && p.ID <= rec.props[i-1].ID) || !finitePose(p.pose) || p.ID == 0 {
			return rec, fmt.Errorf("%w: prop %#x", errDelta, uint64(p.ID))
		}
		rec.props = append(rec.props, p)
	}
	if r.err != nil {
		return rec, r.err
	}
	if len(r.b) != 0 {
		return rec, fmt.Errorf("%w: %d trailing bytes", errDelta, len(r.b))
	}
	return rec, nil
}
