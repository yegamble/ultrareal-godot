package proto

// Vehicle represents one shared household car. Speed is signed along
// the nose (+Z at zero heading). Driver is zero while parked at home.
type Vehicle struct {
	ID       uint64     `json:"id,string"`
	Driver   uint64     `json:"driver,string"`
	Building uint64     `json:"building,string"`
	Pos      [3]float64 `json:"pos"`
	Heading  float32    `json:"heading"`
	Speed    float32    `json:"speed"`
	Kind     uint8      `json:"kind"`
	Phase    uint8      `json:"phase"`
	Purpose  uint8      `json:"purpose"`
}

// VehicleBatch is a complete nearby set. An empty set clears the client.
type VehicleBatch struct {
	Calendar float64   `json:"calendar"`
	Vehicles []Vehicle `json:"vehicles"`
}

func (*VehicleBatch) MsgType() Type { return TypeVehicleBatch }

func (m *VehicleBatch) AppendPayload(d []byte) []byte {
	d = appendU32(appendF64(d, m.Calendar), uint32(len(m.Vehicles)))
	for i := range m.Vehicles {
		v := &m.Vehicles[i]
		d = appendU64(d, v.ID)
		d = appendU64(d, v.Driver)
		d = appendU64(d, v.Building)
		d = appendPos(d, v.Pos)
		d = appendF32(d, v.Heading)
		d = appendF32(d, v.Speed)
		d = append(d, v.Kind, v.Phase, v.Purpose)
	}
	return d
}

func (m *VehicleBatch) DecodePayload(p []byte) error {
	r := rd{b: p}
	m.Calendar = r.f64()
	n := r.count(r.u32(), 59)
	m.Vehicles = m.Vehicles[:0]
	for i := 0; i < n; i++ {
		m.Vehicles = append(m.Vehicles, Vehicle{ID: r.u64(), Driver: r.u64(), Building: r.u64(), Pos: r.pos(), Heading: r.f32(), Speed: r.f32(), Kind: r.u8(), Phase: r.u8(), Purpose: r.u8()})
	}
	return r.err
}
