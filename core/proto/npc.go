package proto

// Population messages added after NpcBatch (docs/PROTOCOL.md, "Population").

// NpcPerson is one entry of NpcIdentity: who a person is and what they
// look like.
type NpcPerson struct {
	ID             uint64   `json:"id,string"`
	Household      uint64   `json:"household,string"`
	Home           uint64   `json:"home,string"` // building id, 0 = none
	AppearanceSeed uint64   `json:"appearance_seed,string"`
	Sex            uint8    `json:"sex"`
	Age            uint8    `json:"age"`
	Occupation     uint8    `json:"occupation"`
	Build          uint8    `json:"build"`
	Skin           uint8    `json:"skin"`
	HairColor      uint8    `json:"hair_color"`
	HairStyle      uint8    `json:"hair_style"`
	Flags          uint8    `json:"flags"`
	HeightM        float32  `json:"height_m"`
	Top            [3]uint8 `json:"top"`
	Bottom         [3]uint8 `json:"bottom"`
	Name           string   `json:"name"`
}

// NpcIdentity (0x8E) describes people entering the active set; it is sent
// before the first NpcBatch that carries them.
type NpcIdentity struct {
	People []NpcPerson `json:"people"`
}

// NpcPlaceEntry is one entry of NpcPlace.
type NpcPlaceEntry struct {
	ID       uint64 `json:"id,string"`
	Building uint64 `json:"building,string"` // 0 = outdoors
	Purpose  uint8  `json:"purpose"`
	Storey   uint8  `json:"storey"`
	Room     uint8  `json:"room"` // room type, 255 = none (outdoors)
}

// NpcPlace (0x8F) reports where active people are and why: sent for every
// person entering the active set and whenever the building, purpose,
// storey or room of an active person changes.
type NpcPlace struct {
	Places []NpcPlaceEntry `json:"places"`
}

func (*NpcIdentity) MsgType() Type { return TypeNpcIdentity }
func (*NpcPlace) MsgType() Type    { return TypeNpcPlace }

const npcPersonMinSize = 4*8 + 8 + 4 + 6 + 2

func (m *NpcIdentity) AppendPayload(d []byte) []byte {
	d = appendU32(d, uint32(len(m.People)))
	for i := range m.People {
		p := &m.People[i]
		d = appendU64(d, p.ID)
		d = appendU64(d, p.Household)
		d = appendU64(d, p.Home)
		d = appendU64(d, p.AppearanceSeed)
		d = append(d, p.Sex, p.Age, p.Occupation, p.Build, p.Skin, p.HairColor, p.HairStyle, p.Flags)
		d = appendF32(d, p.HeightM)
		d = append(d, p.Top[0], p.Top[1], p.Top[2], p.Bottom[0], p.Bottom[1], p.Bottom[2])
		d = appendStr(d, p.Name)
	}
	return d
}

func (m *NpcIdentity) DecodePayload(p []byte) error {
	r := rd{b: p}
	n := r.count(r.u32(), npcPersonMinSize)
	m.People = m.People[:0]
	for i := 0; i < n; i++ {
		var q NpcPerson
		q.ID, q.Household, q.Home, q.AppearanceSeed = r.u64(), r.u64(), r.u64(), r.u64()
		q.Sex, q.Age, q.Occupation, q.Build = r.u8(), r.u8(), r.u8(), r.u8()
		q.Skin, q.HairColor, q.HairStyle, q.Flags = r.u8(), r.u8(), r.u8(), r.u8()
		q.HeightM = r.f32()
		q.Top = [3]uint8{r.u8(), r.u8(), r.u8()}
		q.Bottom = [3]uint8{r.u8(), r.u8(), r.u8()}
		q.Name = r.str()
		m.People = append(m.People, q)
	}
	return r.err
}

const npcPlaceSize = 8 + 8 + 3

func (m *NpcPlace) AppendPayload(d []byte) []byte {
	d = appendU32(d, uint32(len(m.Places)))
	for i := range m.Places {
		e := &m.Places[i]
		d = appendU64(d, e.ID)
		d = appendU64(d, e.Building)
		d = append(d, e.Purpose, e.Storey, e.Room)
	}
	return d
}

func (m *NpcPlace) DecodePayload(p []byte) error {
	r := rd{b: p}
	n := r.count(r.u32(), npcPlaceSize)
	m.Places = m.Places[:0]
	for i := 0; i < n; i++ {
		m.Places = append(m.Places, NpcPlaceEntry{ID: r.u64(), Building: r.u64(), Purpose: r.u8(), Storey: r.u8(), Room: r.u8()})
	}
	return r.err
}
