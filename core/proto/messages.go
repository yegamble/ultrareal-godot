package proto

import (
	"fmt"
)

// ---------------------------------------------------------------- client -> core

// Hello (0x01) opens the session.
type Hello struct {
	ProtoVersion uint32 `json:"proto_version"`
}

// OpenWorld modes.
const (
	OpenLoad         uint8 = 0
	OpenCreate       uint8 = 1
	OpenCreateOrLoad uint8 = 2
)

// OpenWorld (0x02) creates or loads a world.
type OpenWorld struct {
	Mode       uint8  `json:"mode"`
	SaveDir    string `json:"save_dir"`
	ConfigJSON string `json:"config_json"`
}

// SetViewer (0x03) moves the streaming focus.
type SetViewer struct {
	Pos          [3]float64 `json:"pos"`
	LoadRadiusM  float32    `json:"load_radius_m"`
	DetailRadius float32    `json:"detail_radius_m"`
}

// ReportEvents (0x05) carries gameplay/physics outcomes.
type ReportEvents struct {
	Events []Event `json:"events"`
}

// Save kinds.
const (
	SaveManual   uint8 = 0
	SaveAuto     uint8 = 1
	SaveSnapshot uint8 = 2
)

// Save (0x06) commits world state.
type Save struct {
	Kind uint8  `json:"kind"`
	Name string `json:"name"`
}

// GetStats (0x07) requests a Stats reply.
type GetStats struct{}

// EnvControl (0x08) adjusts the environment clock/weather.
type EnvControl struct {
	JSON string `json:"json"`
}

// Reset scopes.
const (
	ResetChunks uint8 = 0
	ResetWorld  uint8 = 1
)

// Reset (0x09) discards deltas for some chunks or the whole world.
type Reset struct {
	Scope  uint8      `json:"scope"`
	Chunks [][2]int32 `json:"chunks"`
}

// Shutdown (0x0A) asks the core to reply Bye and exit.
type Shutdown struct{}

// Tick (0x0B) advances simulation time by DT real seconds.
type Tick struct {
	DT float64 `json:"dt_seconds"`
}

// SnapshotOp ops.
const (
	SnapshotList    uint8 = 0
	SnapshotRestore uint8 = 1
	SnapshotClone   uint8 = 2
)

// SnapshotOp (0x0C) lists, restores or clones snapshots.
type SnapshotOp struct {
	Op        uint8  `json:"op"`
	NameOrDir string `json:"name_or_dir"`
}

func (*Hello) MsgType() Type        { return TypeHello }
func (*OpenWorld) MsgType() Type    { return TypeOpenWorld }
func (*SetViewer) MsgType() Type    { return TypeSetViewer }
func (*ReportEvents) MsgType() Type { return TypeReportEvents }
func (*Save) MsgType() Type         { return TypeSave }
func (*GetStats) MsgType() Type     { return TypeGetStats }
func (*EnvControl) MsgType() Type   { return TypeEnvControl }
func (*Reset) MsgType() Type        { return TypeReset }
func (*Shutdown) MsgType() Type     { return TypeShutdown }
func (*Tick) MsgType() Type         { return TypeTick }
func (*SnapshotOp) MsgType() Type   { return TypeSnapshotOp }

func (m *Hello) AppendPayload(d []byte) []byte { return appendU32(d, m.ProtoVersion) }
func (m *Hello) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.ProtoVersion = r.u32()
	return r.err
}

func (m *OpenWorld) AppendPayload(d []byte) []byte {
	d = appendU8(d, m.Mode)
	d = appendStr(d, m.SaveDir)
	return appendStr(d, m.ConfigJSON)
}
func (m *OpenWorld) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Mode = r.u8()
	m.SaveDir = r.str()
	m.ConfigJSON = r.str()
	return r.err
}

func (m *SetViewer) AppendPayload(d []byte) []byte {
	for _, v := range m.Pos {
		d = appendF64(d, v)
	}
	d = appendF32(d, m.LoadRadiusM)
	return appendF32(d, m.DetailRadius)
}
func (m *SetViewer) DecodePayload(p []byte) error {
	r := rd{b: p}
	for i := range m.Pos {
		m.Pos[i] = r.f64()
	}
	m.LoadRadiusM = r.f32()
	m.DetailRadius = r.f32()
	return r.err
}

func (m *ReportEvents) AppendPayload(d []byte) []byte {
	d = appendU32(d, uint32(len(m.Events)))
	for i := range m.Events {
		d = m.Events[i].appendTo(d)
	}
	return d
}

// DecodePayload decodes all events. An event with an unknown kind cannot be
// skipped (events carry no length), so decoding stops there: the events
// before it are kept and ErrUnknownEvent is returned (see PROTOCOL.md).
func (m *ReportEvents) DecodePayload(p []byte) error {
	r := rd{b: p}
	n := r.count(r.u32(), 1+8) // smallest event: ObjectRemoved
	m.Events = m.Events[:0]
	for i := 0; i < n && r.err == nil; i++ {
		var ev Event
		if err := ev.decode(&r); err != nil {
			return err
		}
		if r.err == nil {
			m.Events = append(m.Events, ev)
		}
	}
	return r.err
}

func (m *Save) AppendPayload(d []byte) []byte { return appendStr(appendU8(d, m.Kind), m.Name) }
func (m *Save) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Kind = r.u8()
	m.Name = r.str()
	return r.err
}

func (*GetStats) AppendPayload(d []byte) []byte { return d }
func (*GetStats) DecodePayload([]byte) error    { return nil }

func (m *EnvControl) AppendPayload(d []byte) []byte { return appendStr(d, m.JSON) }
func (m *EnvControl) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.JSON = r.str()
	return r.err
}

func (m *Reset) AppendPayload(d []byte) []byte {
	d = appendU8(d, m.Scope)
	d = appendU32(d, uint32(len(m.Chunks)))
	for _, c := range m.Chunks {
		d = appendI32(appendI32(d, c[0]), c[1])
	}
	return d
}
func (m *Reset) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Scope = r.u8()
	n := r.count(r.u32(), 8)
	m.Chunks = m.Chunks[:0]
	for i := 0; i < n; i++ {
		m.Chunks = append(m.Chunks, [2]int32{r.i32(), r.i32()})
	}
	return r.err
}

func (*Shutdown) AppendPayload(d []byte) []byte { return d }
func (*Shutdown) DecodePayload([]byte) error    { return nil }

func (m *Tick) AppendPayload(d []byte) []byte { return appendF64(d, m.DT) }
func (m *Tick) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.DT = r.f64()
	return r.err
}

func (m *SnapshotOp) AppendPayload(d []byte) []byte { return appendStr(appendU8(d, m.Op), m.NameOrDir) }
func (m *SnapshotOp) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Op = r.u8()
	m.NameOrDir = r.str()
	return r.err
}

// ---------------------------------------------------------------- events

// EventKind identifies an event inside ReportEvents.
type EventKind uint8

// Event kinds.
const (
	EvObjectMoved         EventKind = 1
	EvComponentDestroyed  EventKind = 2
	EvComponentDamaged    EventKind = 3
	EvTerrainEdit         EventKind = 4
	EvObjectSpawned       EventKind = 5
	EvObjectRemoved       EventKind = 6
	EvVegetationDestroyed EventKind = 7
	EvDebrisSettled       EventKind = 8
	EvDoorState           EventKind = 9
	EvDebrisMoving        EventKind = 10
)

func (k EventKind) String() string {
	switch k {
	case EvObjectMoved:
		return "ObjectMoved"
	case EvComponentDestroyed:
		return "ComponentDestroyed"
	case EvComponentDamaged:
		return "ComponentDamaged"
	case EvTerrainEdit:
		return "TerrainEdit"
	case EvObjectSpawned:
		return "ObjectSpawned"
	case EvObjectRemoved:
		return "ObjectRemoved"
	case EvVegetationDestroyed:
		return "VegetationDestroyed"
	case EvDebrisSettled:
		return "DebrisSettled"
	case EvDoorState:
		return "DoorState"
	case EvDebrisMoving:
		return "DebrisMoving"
	}
	return fmt.Sprintf("EventKind(%d)", uint8(k))
}

// ErrUnknownEvent is returned when ReportEvents contains an unknown kind.
var ErrUnknownEvent = fmt.Errorf("%w: unknown event kind", ErrMalformed)

// Event is a flat tagged union of every event kind (no per-event allocation,
// no interface dispatch). Which fields are meaningful depends on Kind:
//
//	ObjectMoved:          ID, Pos, Rot, Sleeping
//	ComponentDestroyed:   Building, Component, Value (impulse, N*s)
//	ComponentDamaged:     Building, Component, Value (damage 0..1 added)
//	TerrainEdit:          Pos, Radius, Delta
//	ObjectSpawned:        ID (0 = core allocates), ObjKind, Pos, Rot
//	ObjectRemoved:        ID
//	VegetationDestroyed:  Chunk, Index
//	DebrisSettled:        Building, Component, Pos, Rot
//	DoorState:            Building, Component, Open (0 closed, 1 open)
//	DebrisMoving:         Building, Component, Pos, Rot, LinVel, AngVel, Flags
type Event struct {
	Kind      EventKind  `json:"kind"`
	ID        uint64     `json:"id,string"`
	Building  uint64     `json:"building,string"`
	Component uint32     `json:"component"`
	Value     float32    `json:"value"`
	Pos       [3]float64 `json:"pos"`
	Rot       [4]float32 `json:"rot"`
	Sleeping  uint8      `json:"sleeping"`
	Radius    float32    `json:"radius_m"`
	Delta     float32    `json:"delta_m"`
	ObjKind   uint16     `json:"obj_kind"`
	Chunk     [2]int32   `json:"chunk"`
	Index     uint32     `json:"index"`
	Open      uint8      `json:"open"`
	LinVel    [3]float32 `json:"lin_vel"`
	AngVel    [3]float32 `json:"ang_vel"`
	Flags     uint8      `json:"flags"`
}

func appendPos(d []byte, p [3]float64) []byte {
	return appendF64(appendF64(appendF64(d, p[0]), p[1]), p[2])
}

func appendQuat(d []byte, q [4]float32) []byte {
	return appendF32(appendF32(appendF32(appendF32(d, q[0]), q[1]), q[2]), q[3])
}

func (r *rd) pos() [3]float64  { return [3]float64{r.f64(), r.f64(), r.f64()} }
func (r *rd) quat() [4]float32 { return [4]float32{r.f32(), r.f32(), r.f32(), r.f32()} }

// AppendTo appends the event's wire encoding (u8 kind + fields, exactly as
// inside ReportEvents) to d.
func (e *Event) AppendTo(d []byte) []byte { return e.appendTo(d) }

func (e *Event) appendTo(d []byte) []byte {
	d = appendU8(d, uint8(e.Kind))
	switch e.Kind {
	case EvObjectMoved:
		d = appendU64(d, e.ID)
		d = appendPos(d, e.Pos)
		d = appendQuat(d, e.Rot)
		d = appendU8(d, e.Sleeping)
	case EvComponentDestroyed, EvComponentDamaged:
		d = appendU64(d, e.Building)
		d = appendU32(d, e.Component)
		d = appendF32(d, e.Value)
	case EvTerrainEdit:
		d = appendPos(d, e.Pos)
		d = appendF32(d, e.Radius)
		d = appendF32(d, e.Delta)
	case EvObjectSpawned:
		d = appendU64(d, e.ID)
		d = appendU16(d, e.ObjKind)
		d = appendPos(d, e.Pos)
		d = appendQuat(d, e.Rot)
	case EvObjectRemoved:
		d = appendU64(d, e.ID)
	case EvVegetationDestroyed:
		d = appendI32(d, e.Chunk[0])
		d = appendI32(d, e.Chunk[1])
		d = appendU32(d, e.Index)
	case EvDebrisSettled:
		d = appendU64(d, e.Building)
		d = appendU32(d, e.Component)
		d = appendPos(d, e.Pos)
		d = appendQuat(d, e.Rot)
	case EvDoorState:
		d = appendU64(d, e.Building)
		d = appendU32(d, e.Component)
		d = appendU8(d, e.Open)
	case EvDebrisMoving:
		d = appendU64(d, e.Building)
		d = appendU32(d, e.Component)
		d = appendPos(d, e.Pos)
		d = appendQuat(d, e.Rot)
		d = appendF32s(d, e.LinVel[:])
		d = appendF32s(d, e.AngVel[:])
		d = appendU8(d, e.Flags)
	}
	return d
}

func (e *Event) decode(r *rd) error {
	*e = Event{Kind: EventKind(r.u8())}
	switch e.Kind {
	case EvObjectMoved:
		e.ID = r.u64()
		e.Pos = r.pos()
		e.Rot = r.quat()
		e.Sleeping = r.u8()
	case EvComponentDestroyed, EvComponentDamaged:
		e.Building = r.u64()
		e.Component = r.u32()
		e.Value = r.f32()
	case EvTerrainEdit:
		e.Pos = r.pos()
		e.Radius = r.f32()
		e.Delta = r.f32()
	case EvObjectSpawned:
		e.ID = r.u64()
		e.ObjKind = r.u16()
		e.Pos = r.pos()
		e.Rot = r.quat()
	case EvObjectRemoved:
		e.ID = r.u64()
	case EvVegetationDestroyed:
		e.Chunk = [2]int32{r.i32(), r.i32()}
		e.Index = r.u32()
	case EvDebrisSettled:
		e.Building = r.u64()
		e.Component = r.u32()
		e.Pos = r.pos()
		e.Rot = r.quat()
	case EvDoorState:
		e.Building = r.u64()
		e.Component = r.u32()
		e.Open = r.u8()
	case EvDebrisMoving:
		e.Building = r.u64()
		e.Component = r.u32()
		e.Pos = r.pos()
		e.Rot = r.quat()
		e.LinVel = r.vec3()
		e.AngVel = r.vec3()
		e.Flags = r.u8()
	default:
		if r.err == nil {
			return fmt.Errorf("%w %d", ErrUnknownEvent, uint8(e.Kind))
		}
	}
	return nil
}

// ---------------------------------------------------------------- core -> client

// HelloAck (0x81) answers Hello.
type HelloAck struct {
	ProtoVersion uint32 `json:"proto_version"`
	GenVersion   uint32 `json:"gen_version"`
	CoreVersion  string `json:"core_version"`
}

// WorldInfo (0x82) answers OpenWorld.
type WorldInfo struct {
	OK         bool   `json:"ok"`
	Error      string `json:"error"`
	ConfigJSON string `json:"config_json"`
	InfoJSON   string `json:"info_json"`
}

// ComponentChange is one entry of a StructuralUpdate.
type ComponentChange struct {
	Component uint32 `json:"component"`
	NewState  uint8  `json:"new_state"`
}

// StructuralUpdate (0x85) reports components that lost support or were damaged.
type StructuralUpdate struct {
	Building uint64            `json:"building,string"`
	Changes  []ComponentChange `json:"changes"`
}

// SaveResult (0x86) answers Save.
type SaveResult struct {
	OK           bool    `json:"ok"`
	Error        string  `json:"error"`
	BytesWritten uint64  `json:"bytes_written,string"`
	Ms           float32 `json:"ms"`
}

// Stats (0x87) answers GetStats.
type Stats struct {
	JSON string `json:"json"`
}

// EnvState (0x88) is the pushed environment state.
type EnvState struct {
	SimTimeS     float64    `json:"sim_time_s"`
	TimeOfDayH   float32    `json:"time_of_day_h"`
	DayOfYear    float32    `json:"day_of_year"`
	SunDir       [3]float32 `json:"sun_dir"`
	Wind         [3]float32 `json:"wind"`
	TemperatureC float32    `json:"temperature_c"`
	Humidity     float32    `json:"humidity"`
	CloudCover   float32    `json:"cloud_cover"`
	Rain         float32    `json:"rain"`
	Snow         float32    `json:"snow"`
	Fog          float32    `json:"fog"`
	Wetness      float32    `json:"wetness"`
	SnowDepthM   float32    `json:"snow_depth_m"`
	Lightning    float32    `json:"lightning"`
}

// ResetResult (0x89) answers Reset.
type ResetResult struct {
	OK    bool   `json:"ok"`
	Error string `json:"error"`
}

// Bye (0x8A) answers Shutdown; the core exits after sending it.
type Bye struct{}

// SnapshotResult (0x8C) answers SnapshotOp.
type SnapshotResult struct {
	OK    bool   `json:"ok"`
	Error string `json:"error"`
	JSON  string `json:"json"`
}

// Npc is one entry of NpcBatch.
type Npc struct {
	ID       uint64     `json:"id,string"`
	Pos      [3]float64 `json:"pos"`
	Heading  float32    `json:"heading"`
	Speed    float32    `json:"speed"`
	Activity uint8      `json:"activity"`
	Flags    uint8      `json:"flags"`
}

// NpcBatch (0x8D) is the pushed set of individually simulated NPCs.
type NpcBatch struct {
	Npcs []Npc `json:"npcs"`
}

// ChunkDrop (0x91) tells the client to unload a chunk.
type ChunkDrop struct {
	CX int32 `json:"cx"`
	CZ int32 `json:"cz"`
}

func (*HelloAck) MsgType() Type         { return TypeHelloAck }
func (*WorldInfo) MsgType() Type        { return TypeWorldInfo }
func (*StructuralUpdate) MsgType() Type { return TypeStructuralUpdate }
func (*SaveResult) MsgType() Type       { return TypeSaveResult }
func (*Stats) MsgType() Type            { return TypeStats }
func (*EnvState) MsgType() Type         { return TypeEnvState }
func (*ResetResult) MsgType() Type      { return TypeResetResult }
func (*Bye) MsgType() Type              { return TypeBye }
func (*SnapshotResult) MsgType() Type   { return TypeSnapshotResult }
func (*NpcBatch) MsgType() Type         { return TypeNpcBatch }
func (*ChunkDrop) MsgType() Type        { return TypeChunkDrop }

func (m *HelloAck) AppendPayload(d []byte) []byte {
	return appendStr(appendU32(appendU32(d, m.ProtoVersion), m.GenVersion), m.CoreVersion)
}
func (m *HelloAck) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.ProtoVersion, m.GenVersion, m.CoreVersion = r.u32(), r.u32(), r.str()
	return r.err
}

func (m *WorldInfo) AppendPayload(d []byte) []byte {
	d = appendBool(d, m.OK)
	d = appendStr(d, m.Error)
	d = appendStr(d, m.ConfigJSON)
	return appendStr(d, m.InfoJSON)
}
func (m *WorldInfo) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK, m.Error, m.ConfigJSON, m.InfoJSON = r.bool(), r.str(), r.str(), r.str()
	return r.err
}

func (m *StructuralUpdate) AppendPayload(d []byte) []byte {
	d = appendU64(d, m.Building)
	d = appendU32(d, uint32(len(m.Changes)))
	for _, c := range m.Changes {
		d = appendU8(appendU32(d, c.Component), c.NewState)
	}
	return d
}
func (m *StructuralUpdate) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Building = r.u64()
	n := r.count(r.u32(), 5)
	m.Changes = m.Changes[:0]
	for i := 0; i < n; i++ {
		m.Changes = append(m.Changes, ComponentChange{r.u32(), r.u8()})
	}
	return r.err
}

func (m *SaveResult) AppendPayload(d []byte) []byte {
	d = appendBool(d, m.OK)
	d = appendStr(d, m.Error)
	d = appendU64(d, m.BytesWritten)
	return appendF32(d, m.Ms)
}
func (m *SaveResult) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK, m.Error, m.BytesWritten, m.Ms = r.bool(), r.str(), r.u64(), r.f32()
	return r.err
}

func (m *Stats) AppendPayload(d []byte) []byte { return appendStr(d, m.JSON) }
func (m *Stats) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.JSON = r.str()
	return r.err
}

func (m *EnvState) AppendPayload(d []byte) []byte {
	d = appendF64(d, m.SimTimeS)
	d = appendF32(d, m.TimeOfDayH)
	d = appendF32(d, m.DayOfYear)
	d = appendF32s(d, m.SunDir[:])
	d = appendF32s(d, m.Wind[:])
	for _, v := range [...]float32{m.TemperatureC, m.Humidity, m.CloudCover, m.Rain, m.Snow, m.Fog, m.Wetness, m.SnowDepthM, m.Lightning} {
		d = appendF32(d, v)
	}
	return d
}
func (m *EnvState) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.SimTimeS = r.f64()
	m.TimeOfDayH, m.DayOfYear = r.f32(), r.f32()
	m.SunDir = [3]float32{r.f32(), r.f32(), r.f32()}
	m.Wind = [3]float32{r.f32(), r.f32(), r.f32()}
	m.TemperatureC, m.Humidity, m.CloudCover = r.f32(), r.f32(), r.f32()
	m.Rain, m.Snow, m.Fog = r.f32(), r.f32(), r.f32()
	m.Wetness, m.SnowDepthM, m.Lightning = r.f32(), r.f32(), r.f32()
	return r.err
}

func (m *ResetResult) AppendPayload(d []byte) []byte { return appendStr(appendBool(d, m.OK), m.Error) }
func (m *ResetResult) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK, m.Error = r.bool(), r.str()
	return r.err
}

func (*Bye) AppendPayload(d []byte) []byte { return d }
func (*Bye) DecodePayload([]byte) error    { return nil }

func (m *SnapshotResult) AppendPayload(d []byte) []byte {
	return appendStr(appendStr(appendBool(d, m.OK), m.Error), m.JSON)
}
func (m *SnapshotResult) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.OK, m.Error, m.JSON = r.bool(), r.str(), r.str()
	return r.err
}

const npcSize = 8 + 24 + 4 + 4 + 1 + 1

func (m *NpcBatch) AppendPayload(d []byte) []byte {
	d = appendU32(d, uint32(len(m.Npcs)))
	for i := range m.Npcs {
		n := &m.Npcs[i]
		d = appendU64(d, n.ID)
		d = appendPos(d, n.Pos)
		d = appendF32(d, n.Heading)
		d = appendF32(d, n.Speed)
		d = appendU8(d, n.Activity)
		d = appendU8(d, n.Flags)
	}
	return d
}
func (m *NpcBatch) DecodePayload(p []byte) error {
	r := rd{b: p}
	n := r.count(r.u32(), npcSize)
	m.Npcs = m.Npcs[:0]
	for i := 0; i < n; i++ {
		m.Npcs = append(m.Npcs, Npc{ID: r.u64(), Pos: r.pos(), Heading: r.f32(), Speed: r.f32(), Activity: r.u8(), Flags: r.u8()})
	}
	return r.err
}

func (m *ChunkDrop) AppendPayload(d []byte) []byte { return appendI32(appendI32(d, m.CX), m.CZ) }
func (m *ChunkDrop) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.CX, m.CZ = r.i32(), r.i32()
	return r.err
}
