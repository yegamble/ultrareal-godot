package proto

// Navigation messages (docs/PROTOCOL.md, "Obstacles" and "Routes"): the
// client reports the player and other large bodies the population must
// walk around, and asks for walkable routes on the settlement's walkway
// network.

// Message types.
const (
	TypeObstacles Type = 0x0E
	TypeGetRoute  Type = 0x0F
	TypeRoute     Type = 0x92
)

// Obstacle kinds.
const (
	ObstaclePlayer uint8 = 0 // the player's body
	ObstacleBody   uint8 = 1 // another large body (vehicle, crate, debris pile...)
)

// MaxObstacles is the largest obstacle set the core uses; extra entries are
// ignored.
const MaxObstacles = 32

// Obstacle is an upright cylinder standing on Pos (world, base centre).
type Obstacle struct {
	Kind    uint8      `json:"kind"`
	Pos     [3]float64 `json:"pos"`
	RadiusM float32    `json:"radius_m"`
	HeightM float32    `json:"height_m"`
}

// Obstacles (0x0E) replaces the set of client-reported obstacles (an empty
// list clears it).
type Obstacles struct {
	Obstacles []Obstacle `json:"obstacles"`
}

// Route modes.
const (
	RouteWalk uint8 = 0 // pedestrian: sidewalks, crossings, paths
)

// GetRoute (0x0F) asks for a route between two world positions (x, z).
type GetRoute struct {
	From [2]float64 `json:"from"`
	To   [2]float64 `json:"to"`
	Mode uint8      `json:"mode"`
}

// Route point kinds: the kind of the leg that ends at the point.
const (
	RouteStart    uint8 = 0 // the first point
	RouteSidewalk uint8 = 1
	RouteCrossing uint8 = 2 // crosses a carriageway at a junction
	RoutePath     uint8 = 3 // front path, park path
	RouteOffNet   uint8 = 4 // straight leg between a request position and the network
)

// RoutePoint is one vertex of a route polyline.
type RoutePoint struct {
	Pos  [3]float64 `json:"pos"`
	Kind uint8      `json:"kind"`
}

// Route (0x92) answers GetRoute.
type Route struct {
	OK      bool         `json:"ok"`
	Error   string       `json:"error"`
	LengthM float32      `json:"length_m"`
	Points  []RoutePoint `json:"points"`
}

func (*Obstacles) MsgType() Type { return TypeObstacles }
func (*GetRoute) MsgType() Type  { return TypeGetRoute }
func (*Route) MsgType() Type     { return TypeRoute }

const (
	obstacleSize   = 1 + 3*8 + 2*4
	routePointSize = 3*8 + 1
)

func (m *Obstacles) AppendPayload(d []byte) []byte {
	d = appendU32(d, uint32(len(m.Obstacles)))
	for i := range m.Obstacles {
		o := &m.Obstacles[i]
		d = appendU8(d, o.Kind)
		for _, v := range o.Pos {
			d = appendF64(d, v)
		}
		d = appendF32(d, o.RadiusM)
		d = appendF32(d, o.HeightM)
	}
	return d
}

func (m *Obstacles) DecodePayload(p []byte) error {
	r := rd{b: p}
	n := r.count(r.u32(), obstacleSize)
	m.Obstacles = m.Obstacles[:0]
	for i := 0; i < n && r.err == nil; i++ {
		o := Obstacle{Kind: r.u8()}
		o.Pos = [3]float64{r.f64(), r.f64(), r.f64()}
		o.RadiusM, o.HeightM = r.f32(), r.f32()
		m.Obstacles = append(m.Obstacles, o)
	}
	return r.err
}

func (m *GetRoute) AppendPayload(d []byte) []byte {
	d = appendF64(d, m.From[0])
	d = appendF64(d, m.From[1])
	d = appendF64(d, m.To[0])
	d = appendF64(d, m.To[1])
	return appendU8(d, m.Mode)
}

func (m *GetRoute) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.From = [2]float64{r.f64(), r.f64()}
	m.To = [2]float64{r.f64(), r.f64()}
	m.Mode = r.u8()
	return r.err
}

func (m *Route) AppendPayload(d []byte) []byte {
	d = appendBool(d, m.OK)
	d = appendStr(d, m.Error)
	d = appendF32(d, m.LengthM)
	d = appendU32(d, uint32(len(m.Points)))
	for i := range m.Points {
		pt := &m.Points[i]
		for _, v := range pt.Pos {
			d = appendF64(d, v)
		}
		d = appendU8(d, pt.Kind)
	}
	return d
}

func (m *Route) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK = r.bool()
	m.Error = r.str()
	m.LengthM = r.f32()
	n := r.count(r.u32(), routePointSize)
	m.Points = m.Points[:0]
	for i := 0; i < n && r.err == nil; i++ {
		pt := RoutePoint{Pos: [3]float64{r.f64(), r.f64(), r.f64()}}
		pt.Kind = r.u8()
		m.Points = append(m.Points, pt)
	}
	return r.err
}
