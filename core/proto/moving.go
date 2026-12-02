package proto

// In-flight debris (protocol version 2): detached building components that
// were still moving when the client last reported them (DebrisMoving), and
// the core's request for that report before an autosave (SaveRequest).

// SecMoving is the MOVING section tag: detached components in flight with
// their last reported pose and velocity. It belongs to BUILDINGS like DEBRIS
// (BUILDINGS without MOVING means none is in flight).
const SecMoving uint16 = 9

// MovingQuiet (MovingPiece.Flags / Event.Flags of DebrisMoving) marks a
// piece whose contacts must not damage buildings: the repair of a save
// written before in-flight debris existed (see PROTOCOL.md, Persistence).
const MovingQuiet uint8 = 1

// MovingFlagsMask holds every defined MovingPiece flag.
const MovingFlagsMask = MovingQuiet

// MaxDebrisSpeed bounds the linear speed (m/s) and spin (rad/s) a DebrisMoving
// report may carry; faster values are rejected as invalid.
const MaxDebrisSpeed = 1000

// Moving is section 9.
type Moving struct {
	Pieces []MovingPiece `json:"pieces"`
}

// MovingPiece is the last reported state of one detached component in
// flight.
type MovingPiece struct {
	Building  uint64     `json:"building,string"`
	Component uint32     `json:"component"`
	Pos       [3]float64 `json:"pos"`     // world position of the component centre
	Rot       [4]float32 `json:"rot"`     // world rotation quaternion x, y, z, w
	LinVel    [3]float32 `json:"lin_vel"` // world linear velocity, m/s
	AngVel    [3]float32 `json:"ang_vel"` // world angular velocity, rad/s
	Flags     uint8      `json:"flags"`   // MovingQuiet
}

const movingSize = 8 + 4 + 24 + 16 + 12 + 12 + 1

func (p *MovingPiece) appendTo(d []byte) []byte {
	d = appendU64(d, p.Building)
	d = appendU32(d, p.Component)
	d = appendPos(d, p.Pos)
	d = appendQuat(d, p.Rot)
	d = appendF32s(d, p.LinVel[:])
	d = appendF32s(d, p.AngVel[:])
	return appendU8(d, p.Flags)
}

func (r *rd) vec3() [3]float32 { return [3]float32{r.f32(), r.f32(), r.f32()} }

func (m *Moving) decode(r *rd) {
	n := r.count(r.u32(), movingSize)
	m.Pieces = make([]MovingPiece, 0, n)
	for j := 0; j < n; j++ {
		m.Pieces = append(m.Pieces, MovingPiece{Building: r.u64(), Component: r.u32(), Pos: r.pos(), Rot: r.quat(),
			LinVel: r.vec3(), AngVel: r.vec3(), Flags: r.u8()})
	}
}

// TypeSaveRequest is the core's request for the client's in-flight report
// before it commits (autosave of a world with debris in flight).
const TypeSaveRequest Type = 0x93

// SaveRequest (0x93, pushed with req 0): the core wants to commit with save
// kind Kind (SaveAuto). The client answers by reporting every detached
// component still moving (DebrisMoving) and then sending Save with that
// kind and req 0; the core commits when the Save arrives (or on its own
// after a grace period, see PROTOCOL.md).
type SaveRequest struct {
	Kind uint8 `json:"kind"`
}

// MsgType implements Message.
func (*SaveRequest) MsgType() Type { return TypeSaveRequest }

// AppendPayload implements Message.
func (m *SaveRequest) AppendPayload(d []byte) []byte { return appendU8(d, m.Kind) }

// DecodePayload implements Message.
func (m *SaveRequest) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Kind = r.u8()
	return r.err
}
