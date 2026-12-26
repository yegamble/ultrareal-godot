package settle

import (
	"math"
	"slices"

	"ultrareal/core/material"
	"ultrareal/core/world"
)

// Vertical dimensions of houses (metres). Floor-to-floor = wall + slab.
const (
	groundFloor = 0.15 // top of the foundation slab above the pad
	foundDepth  = 0.5  // foundation slab thickness (to -0.35)
	wallH       = 2.6
	slabT       = 0.25
	ceilT       = 0.2
	storeyH     = wallH + slabT
	stairRun    = 3.9 // 15 goings × 0.26 m for a 2.85 m rise (16 risers × 0.178 m)
	stairW      = 0.95
	entryLen    = 1.45 // entry area between front door and first step
	partT       = 0.1
)

// RoomType classifies rooms.
type RoomType uint8

const (
	RoomHall RoomType = iota
	RoomLiving
	RoomKitchen
	RoomDining
	RoomBedroom
	RoomMaster
	RoomBathroom
	RoomWC
	RoomUtility
	RoomStudy
	RoomFamily
	RoomGarage
)

var roomNames = [...]string{"hall", "living", "kitchen", "dining", "bedroom", "master_bedroom",
	"bathroom", "wc", "utility", "study", "family", "garage"}

func (t RoomType) String() string { return roomNames[t] }

// Room is a rectangular room; X0..X1, Z0..Z1 are the clear interior
// (between wall faces) in building-local coordinates, Floor its floor level.
type Room struct {
	Type   RoomType `json:"type"`
	Storey int      `json:"storey"`
	Mass   int      `json:"mass"`
	X0     float64  `json:"x0"`
	Z0     float64  `json:"z0"`
	X1     float64  `json:"x1"`
	Z1     float64  `json:"z1"`
	Floor  float64  `json:"floor"`
}

// Area returns the clear floor area.
func (r Room) Area() float64 { return (r.X1 - r.X0) * (r.Z1 - r.Z0) }

// DoorKind classifies doors.
type DoorKind uint8

const (
	DoorInterior DoorKind = iota
	DoorFront
	DoorBack
	DoorGarage // vehicle door
	DoorSide
)

// Door is an opening between two rooms (or a room and the outside, -1)
// through a wall running along Axis (0: along X, 1: along Z) whose
// centre line is at Line; it spans A..B along the wall and floor..Head.
type Door struct {
	Kind   DoorKind `json:"kind"`
	Storey int      `json:"storey"`
	Axis   int      `json:"axis"`
	Line   float64  `json:"line"`
	A      float64  `json:"a"`
	B      float64  `json:"b"`
	Head   float64  `json:"head"` // above the storey floor
	RoomA  int      `json:"room_a"`
	RoomB  int      `json:"room_b"`
}

// Window is a glazed opening in an exterior wall.
type Window struct {
	Storey int     `json:"storey"`
	Room   int     `json:"room"`
	Axis   int     `json:"axis"`
	Line   float64 `json:"line"`
	A      float64 `json:"a"`
	B      float64 `json:"b"`
	Sill   float64 `json:"sill"` // above the storey floor
	Head   float64 `json:"head"`
}

// massRole names the blocks a footprint is composed of.
type massRole uint8

const (
	roleMain massRole = iota
	roleWing
	roleGarage
)

// Mass is one rectangular block of the footprint with its own storey count
// and roof.
type Mass struct {
	X0, Z0, X1, Z1 float64
	Floors         int
	Role           massRole
	Hip            bool
	RidgeX         bool // ridge runs along local X
	Pitch          float64
}

func (m Mass) contains(x, z float64) bool { return x > m.X0 && x < m.X1 && z > m.Z0 && z < m.Z1 }

// wallKind distinguishes wall lines.
type wallKind uint8

const (
	wallExterior  wallKind = iota // on the outline (may contain party portions)
	wallBearing                   // interior load-bearing (hall walls under an upper floor)
	wallPartition                 // non-bearing interior partition
)

// wallLine is a straight wall strip before it is split around openings.
type wallLine struct {
	storey int
	axis   int     // 0 runs along X (constant z), 1 runs along Z
	c0, c1 float64 // thickness range across the wall
	a, b   float64 // extent along the wall
	kind   wallKind
	open   []opening
}

type opening struct {
	a, b, v0, v1 float64 // along-wall extent, heights above the storey floor
	door         int     // index into doors, or -1
	window       int     // index into windows, or -1
}

func (w *wallLine) mid() float64 { return (w.c0 + w.c1) / 2 }

// wallStyle is the wall system of a house.
type wallStyle struct {
	ext, bearing      material.ID
	tExt, tBearing    float64
	fillExt, fillBear float64
	sfExt, sfBear     float64
	roof              material.ID
	roofT             float64 // covering thickness
	finish            uint16  // facade finish for the renderer (Building.Style low byte)
}

var styles = [...]wallStyle{
	// Platform timber frame: 38×140 studs @ 400 mm with sheathing and siding.
	{ext: material.Timber, bearing: material.Timber, tExt: 0.2, tBearing: 0.15, fillExt: 0.6, fillBear: 0.5,
		sfExt: 0.15, sfBear: 0.15, roof: material.RoofShingle, roofT: 0.012, finish: 0},
	// Brick masonry cavity wall, timber floors, clay tile roof.
	{ext: material.BrickMasonry, bearing: material.BrickMasonry, tExt: 0.3, tBearing: 0.2, fillExt: 0.85, fillBear: 0.9,
		sfExt: 0.8, sfBear: 0.9, roof: material.Ceramic, roofT: 0.025, finish: 1},
	// Rubble / dressed stone walls, timber partitions, tile roof.
	{ext: material.Stone, bearing: material.Timber, tExt: 0.45, tBearing: 0.15, fillExt: 0.9, fillBear: 0.5,
		sfExt: 0.5, sfBear: 0.15, roof: material.Ceramic, roofT: 0.025, finish: 2},
}

// Building is a generated house.
type Building struct {
	ID     world.EntityID `json:"id"`
	Lot    int            `json:"lot"`
	Origin [3]float64     `json:"origin"` // world position of the local origin (ground-floor centre on the pad)
	Yaw    float64        `json:"yaw"`
	Style  uint16         `json:"style"` // low byte: facade finish (0 timber siding, 1 brick, 2 stone); high byte: archetype
	Floors uint8          `json:"floors"`
	Flags  uint8          `json:"flags"` // 1 garage, 2 chimney, 4 hip roof

	Archetype string     `json:"archetype"`
	Masses    []Mass     `json:"masses"`
	Rooms     []Room     `json:"rooms"`
	Doors     []Door     `json:"doors"`
	Windows   []Window   `json:"windows"`
	HalfW     float64    `json:"half_w"` // half extents of the local bounding box (incl. chimney, excl. roof overhang)
	HalfD     float64    `json:"half_d"`
	Driveway  [2]float64 `json:"driveway"` // local x and z where the driveway meets the house (garage door or parking)

	// Components are the exterior and structural components (protocol
	// head), in stable order; Links their support graph.
	Components []Component `json:"components"`
	Links      []Link      `json:"links"`

	style     wallStyle
	walls     []wallLine // interior walls emitted with the interior (partitions)
	doorPiers [][2]int   // per door: head component indices of the jamb piers (-1 if in a tail wall)
	stair     *stairSpec
	seed      uint64
}

// Building flags.
const (
	BuildingHasGarage  uint8 = 1
	BuildingHasChimney uint8 = 2
	BuildingHipRoof    uint8 = 4
)

type stairSpec struct {
	x0, x1, z0, z1 float64 // footprint of the first flight
}

// Consecutive flights double back on opposite sides of the hall. A flight
// cannot sit directly above the previous one: its collision hull is solid.
func (b *Building) flight(k int) stairSpec {
	st := *b.stair
	if k%2 != 0 {
		st.x0, st.x1 = -st.x1, -st.x0
	}
	return st
}

// house is the construction state of one building.
type house struct {
	compact   bool
	connected bool
	rng       *rng
	b         *Building
	st        wallStyle
	walls     []wallLine // all wall lines (exterior, party, bearing, partitions)
	// per storey: zone layout of the main block
	hall []hallInfo
	fitW float64
}

type hallInfo struct {
	x0, x1     float64 // hall clear width
	wallX      []float64
	room       int
	stairSideA bool // stair runs along the hall's low-x wall
}

// fit constraints for a house on a lot.
type houseFit struct {
	maxW, maxD float64 // available footprint extents (local X along the street, Z depth)
}

// newHouse generates the exterior/structural shell and floor plan of a
// house that fits in fit, or nil if nothing sensible fits.
func newHouse(seed uint64, lotIndex int, p params, fit houseFit) *Building {
	rng := newRand(derive(seed, domBuilding, int64(lotIndex)))
	h := &house{connected: p.connected, rng: rng, b: &Building{Lot: lotIndex, seed: seed}, fitW: fit.maxW}
	u := rng.Float64() * (p.style.timber + p.style.brick + p.style.stone)
	si := 0
	switch {
	case u < p.style.timber:
		si = 0
	case u < p.style.timber+p.style.brick:
		si = 1
	default:
		si = 2
	}
	h.st = styles[si]
	if p.midRise >= 3 {
		// Concrete shear walls and insulated precast facade panels.
		h.st = wallStyle{ext: material.ReinforcedConcrete, bearing: material.ReinforcedConcrete,
			tExt: .3, tBearing: .2, fillExt: .65, fillBear: 1, sfExt: .65, sfBear: 1, finish: uint16(si)}
	}
	h.b.style = h.st
	if !h.massing(p, fit) {
		return nil
	}
	h.outline()
	h.floorPlan()
	h.connect()
	h.fenestrate()
	if h.connected {
		h.daylight()
	}
	h.emit()
	return h.b
}

func snap(x float64) float64 { return math.Round(x*20) / 20 }

// massing chooses the archetype and block dimensions.
func (h *house) massing(p params, fit houseFit) bool {
	r := h.rng
	if p.midRise >= 3 {
		if fit.maxW < 10.5 || fit.maxD < 10 {
			return false
		}
		// Keep the clear span from the hall to the facade below 3.8 m.
		w := math.Floor(20*r.Range(10.5, math.Min(11.5, fit.maxW))) / 20
		d := math.Floor(20*r.Range(10, math.Min(14, fit.maxD))) / 20
		b := h.b
		b.HalfW, b.HalfD = w/2, d/2
		b.Floors, b.Archetype = uint8(p.midRise), "midrise"
		b.Style = h.st.finish | uint16(archCode(b.Archetype))<<8
		b.Masses = []Mass{{X0: -w / 2, X1: w / 2, Z0: -d / 2, Z1: d / 2, Floors: p.midRise, Role: roleMain}}
		return true
	}
	floors := 1
	if r.Chance(p.twoStorey) {
		floors = 2
	}
	// Garage widths give ≥ 3.4 m (single) / 6 m (double) clear inside.
	tg := h.st.tExt - 0.2
	garage := r.Chance(p.garage) && fit.maxW >= 8+3.6+tg+0.5
	gw := 0.0
	if garage {
		gw = 3.6 + tg
		if fit.maxW >= 8+6.2+tg+0.5 && r.Chance(0.55) {
			gw = 6.2 + tg
		}
	}
	maxMainW := math.Min(13.5, fit.maxW-gw)
	minD := 7.6
	if maxMainW < 7.2 || fit.maxD < minD {
		return false
	}
	W := snap(r.Range(math.Min(8, maxMainW), maxMainW))
	if floors == 1 && W-2*h.st.tExt < 1.25+2*2.7+2*partT {
		floors = 2 // narrow plans need a side hall, which only works on two floors
	}
	maxMainD := math.Min(11, fit.maxD)
	D := snap(r.Range(minD, math.Max(minD, math.Min(maxMainD, minD+2.8))))
	main := Mass{X0: -W / 2, Z0: -D / 2, X1: W / 2, Z1: D / 2, Floors: floors, Role: roleMain}
	main.RidgeX = W >= D || r.Chance(0.2)
	main.Hip = r.Chance(p.style.hip)
	main.Pitch = h.pitch(p.style.pitchDeg)
	masses := []Mass{main}
	arch := "rect"
	// Wing: L (back corner), T (back centre) or front-projecting gable.
	spareD := fit.maxD - D
	switch k := r.Intn(4); {
	case k == 1 && spareD >= 3.6 && W >= 8.5:
		ww := snap(r.Range(4, math.Min(6.5, W*0.6)))
		wd := snap(r.Range(3.6, math.Min(6, spareD)))
		left := r.Chance(0.5)
		x0 := main.X0
		if !left {
			x0 = main.X1 - ww
		}
		if garage { // keep the wing away from the garage side
			x0 = main.X0
			if left {
				x0 = main.X1 - ww
			}
		}
		masses = append(masses, Mass{X0: x0, Z0: main.Z0 - wd, X1: x0 + ww, Z1: main.Z0, Floors: wingFloors(r, floors), Role: roleWing, Pitch: main.Pitch})
		arch = "L"
	case k == 2 && spareD >= 3.6 && W >= 9:
		ww := snap(r.Range(4, math.Min(6, W*0.5)))
		wd := snap(r.Range(3.6, math.Min(6, spareD)))
		x0 := snap(-ww / 2)
		masses = append(masses, Mass{X0: x0, Z0: main.Z0 - wd, X1: x0 + ww, Z1: main.Z0, Floors: wingFloors(r, floors), Role: roleWing, Pitch: main.Pitch})
		arch = "T"
	case k == 3 && spareD >= 3.2 && W >= 9 && !garage:
		ww := snap(r.Range(3.8, math.Min(5.5, W*0.45)))
		wd := snap(r.Range(3.2, math.Min(4.2, spareD)))
		x0 := main.X0
		if r.Chance(0.5) {
			x0 = main.X1 - ww
		}
		masses = append(masses, Mass{X0: x0, Z0: main.Z1, X1: x0 + ww, Z1: main.Z1 + wd, Floors: wingFloors(r, floors), Role: roleWing, Pitch: main.Pitch})
		arch = "front_gable"
	}
	if garage {
		gd := snap(r.Range(6, 6.6) + 2*tg)
		// Façade offsets are 0 or clearly more than a wall thickness, so
		// wall strips never form jogs thinner than the wall.
		set := 0.0
		if r.Chance(0.5) {
			set = snap(r.Range(0.6, 1.2))
		}
		z1 := main.Z1 - set
		z0 := z1 - gd
		backWing := len(masses) > 1 && masses[1].Z1 <= main.Z0+1e-9
		if math.Abs(z0-main.Z0) < 0.6 || (z0 < main.Z0 && backWing) {
			z0 = main.Z0 // align with the back wall; never wrap around a back wing
		}
		x0, x1 := main.X1, main.X1+gw
		if r.Chance(0.5) {
			x0, x1 = main.X0-gw, main.X0
		}
		masses = append(masses, Mass{X0: x0, Z0: z0, X1: x1, Z1: z1, Floors: 1, Role: roleGarage, RidgeX: true, Pitch: main.Pitch})
		arch += "+garage"
		h.b.Flags |= BuildingHasGarage
	}
	// Secondary roofs: ridge perpendicular to the wall they abut.
	for i := 1; i < len(masses); i++ {
		m := &masses[i]
		m.RidgeX = m.Role == roleGarage
	}
	if main.Hip {
		h.b.Flags |= BuildingHipRoof
	}
	// Recentre on the footprint bounding box.
	minX, minZ, maxX, maxZ := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
	for _, m := range masses {
		minX, minZ = math.Min(minX, m.X0), math.Min(minZ, m.Z0)
		maxX, maxZ = math.Max(maxX, m.X1), math.Max(maxZ, m.Z1)
	}
	if maxX-minX > fit.maxW+1e-9 || maxZ-minZ > fit.maxD+1e-9 {
		return false
	}
	cx, cz := snap((minX+maxX)/2), snap((minZ+maxZ)/2)
	for i := range masses {
		masses[i].X0 -= cx
		masses[i].X1 -= cx
		masses[i].Z0 -= cz
		masses[i].Z1 -= cz
	}
	h.b.Masses = masses
	h.b.Archetype = arch
	h.b.Floors = uint8(floors)
	h.b.HalfW, h.b.HalfD = (maxX-minX)/2, (maxZ-minZ)/2
	h.b.Style = h.st.finish | uint16(archCode(arch))<<8
	return true
}

func archCode(a string) int {
	return slices.Index([]string{"rect", "L", "T", "front_gable", "rect+garage", "L+garage", "T+garage", "midrise"}, a) + 1
}

func wingFloors(r *rng, main int) int {
	if main > 1 && r.Chance(0.35) {
		return main
	}
	return 1
}

func (h *house) pitch(addDeg float64) float64 {
	lo, hi := 35.0, 45.0 // tiles
	if h.st.roof == material.RoofShingle {
		lo, hi = 26, 38
	}
	return h.rng.Range(lo+addDeg, hi+addDeg) * math.Pi / 180
}

// storeyOwner returns the index of the mass occupying (x, z) at storey k, or -1.
func (b *Building) storeyOwner(k int, x, z float64) int {
	for i, m := range b.Masses {
		if m.Floors > k && m.contains(x, z) {
			return i
		}
	}
	return -1
}

// floorY returns the floor level of storey k.
func floorY(k int) float64 { return groundFloor + float64(k)*storeyH }

// outline computes the exterior/party wall strips of every storey from the
// union of the masses: boundary edges between differently owned cells of
// the compressed grid, merged along lines, placed inside the owning (or
// dominant) mass, with X-walls running through corners and Z-walls trimmed.
func (h *house) outline() {
	b := h.b
	t := h.st.tExt
	var xs, zs []float64
	for _, m := range b.Masses {
		xs = append(xs, m.X0, m.X1)
		zs = append(zs, m.Z0, m.Z1)
	}
	slices.Sort(xs)
	slices.Sort(zs)
	xs = slices.Compact(xs)
	zs = slices.Compact(zs)
	maxF := 0
	for _, m := range b.Masses {
		maxF = max(maxF, m.Floors)
	}
	for k := range maxF {
		owner := func(i, j int) int { // cell i in [xs[i],xs[i+1]], j likewise; -1 outside grid
			if i < 0 || j < 0 || i >= len(xs)-1 || j >= len(zs)-1 {
				return -1
			}
			return b.storeyOwner(k, (xs[i]+xs[i+1])/2, (zs[j]+zs[j+1])/2)
		}
		type seg struct {
			line, lo, hi float64
			plus         bool // strip on the + side of the line
		}
		var xw, zw []seg
		// Z-walls on vertical grid lines x = xs[i].
		for i := range xs {
			for j := 0; j < len(zs)-1; j++ {
				a, c := owner(i-1, j), owner(i, j)
				if a == c {
					continue
				}
				plus := a == -1 || (c != -1 && c < a)
				s := seg{xs[i], zs[j], zs[j+1], plus}
				if n := len(zw); n > 0 && zw[n-1].line == s.line && zw[n-1].plus == s.plus && math.Abs(zw[n-1].hi-s.lo) < 1e-9 {
					zw[n-1].hi = s.hi
				} else {
					zw = append(zw, s)
				}
			}
		}
		for j := range zs {
			for i := 0; i < len(xs)-1; i++ {
				a, c := owner(i, j-1), owner(i, j)
				if a == c {
					continue
				}
				plus := a == -1 || (c != -1 && c < a)
				s := seg{zs[j], xs[i], xs[i+1], plus}
				if n := len(xw); n > 0 && xw[n-1].line == s.line && xw[n-1].plus == s.plus && math.Abs(xw[n-1].hi-s.lo) < 1e-9 {
					xw[n-1].hi = s.hi
				} else {
					xw = append(xw, s)
				}
			}
		}
		strip := func(s seg) (float64, float64) {
			if s.plus {
				return s.line, s.line + t
			}
			return s.line - t, s.line
		}
		var xl []wallLine
		for _, s := range xw {
			c0, c1 := strip(s)
			a, bb := s.lo, s.hi
			for _, z := range zw { // extend through corners
				if s.line < z.lo-1e-9 || s.line > z.hi+1e-9 {
					continue
				}
				zc0, zc1 := strip(z)
				if math.Abs(z.line-s.lo) < 1e-9 && zc1 <= a+1e-9 {
					a = math.Min(a, zc0)
				}
				if math.Abs(z.line-s.hi) < 1e-9 && zc0 >= bb-1e-9 {
					bb = math.Max(bb, zc1)
				}
			}
			xl = append(xl, wallLine{storey: k, axis: 0, c0: c0, c1: c1, a: a, b: bb, kind: wallExterior})
		}
		h.walls = append(h.walls, xl...)
		for _, s := range zw {
			c0, c1 := strip(s)
			pieces := [][2]float64{{s.lo, s.hi}}
			for _, x := range xl {
				if x.a >= c1-1e-9 || x.b <= c0+1e-9 {
					continue
				}
				var next [][2]float64
				for _, pc := range pieces {
					if x.c1 <= pc[0]+1e-9 || x.c0 >= pc[1]-1e-9 {
						next = append(next, pc)
						continue
					}
					if x.c0 > pc[0]+1e-9 {
						next = append(next, [2]float64{pc[0], x.c0})
					}
					if x.c1 < pc[1]-1e-9 {
						next = append(next, [2]float64{x.c1, pc[1]})
					}
				}
				pieces = next
			}
			for _, pc := range pieces {
				if pc[1]-pc[0] > 0.05 {
					h.walls = append(h.walls, wallLine{storey: k, axis: 1, c0: c0, c1: c1, a: pc[0], b: pc[1], kind: wallExterior})
				}
			}
		}
	}
}

// interior returns the clear interior rectangle of mass i at storey k:
// the mass rectangle minus the exterior/party strips lying inside it.
func (h *house) interior(i, k int) (x0, z0, x1, z1 float64) {
	m := h.b.Masses[i]
	x0, z0, x1, z1 = m.X0, m.Z0, m.X1, m.Z1
	for _, w := range h.walls {
		if w.storey != k || w.kind != wallExterior {
			continue
		}
		if w.axis == 0 { // along X at z in [c0,c1]
			if w.b <= m.X0+1e-9 || w.a >= m.X1-1e-9 {
				continue
			}
			if math.Abs(w.c0-m.Z0) < 1e-9 {
				z0 = math.Max(z0, w.c1)
			}
			if math.Abs(w.c1-m.Z1) < 1e-9 {
				z1 = math.Min(z1, w.c0)
			}
		} else {
			if w.b <= m.Z0+1e-9 || w.a >= m.Z1-1e-9 {
				continue
			}
			if math.Abs(w.c0-m.X0) < 1e-9 {
				x0 = math.Max(x0, w.c1)
			}
			if math.Abs(w.c1-m.X1) < 1e-9 {
				x1 = math.Min(x1, w.c0)
			}
		}
	}
	return
}

// roomSpec is an entry of a zone programme: relative share of the zone
// length, minimum length and minimum floor area (the effective minimum
// length is max(min, area / zone width)), and a keep priority — when a
// zone is too short, the lowest-priority room is dropped first; essential
// rooms (priority 9) are never dropped.
type roomSpec struct {
	t      RoomType
	weight float64
	min    float64
	area   float64
	prio   int
}

var (
	rsLiving   = roomSpec{RoomLiving, 0.55, 3.4, 12, 9}
	rsKitchen  = roomSpec{RoomKitchen, 0.45, 2.6, 7.5, 9}
	rsDining   = roomSpec{RoomDining, 0.4, 2.8, 8, 2}
	rsWC       = roomSpec{RoomWC, 0.12, 1.45, 1.6, 1}
	rsUtility  = roomSpec{RoomUtility, 0.25, 1.9, 3, 1}
	rsBedroom  = roomSpec{RoomBedroom, 0.42, 2.7, 8, 9}
	rsBedroom2 = roomSpec{RoomBedroom, 0.42, 2.7, 8, 4}
	rsMaster   = roomSpec{RoomMaster, 0.55, 3.2, 10.5, 3}
	rsBathroom = roomSpec{RoomBathroom, 0.25, 2.1, 4, 9}
)

// floorPlan lays out the rooms of every storey: a hall running front to
// back through the main block (centre hall, or side hall on narrow plans)
// with rooms sliced along it on each side, so every room adjoins the hall;
// wings and garages are single rooms.
func (h *house) floorPlan() {
	b := h.b
	main := b.Masses[0]
	twoStorey := main.Floors > 1
	for k := range main.Floors {
		ix0, iz0, ix1, iz1 := h.interior(0, k)
		Wn := ix1 - ix0
		if h.connected && !twoStorey && Wn >= 7.75-1e-6 && iz1-iz0 >= 7.2-1e-6 && iz1-iz0 < 7.85 {
			// A one-bedroom bungalow can give the street frontage to the
			// living room. The short private lobby fits behind it.
			h.bungalow(ix0, iz0, ix1, iz1)
			continue
		}
		hallW := 1.25
		if h.connected && !twoStorey {
			// Keep a clear metre for the passage and give the balance to the rooms.
			hallW = snap(h.rng.Range(1.15, 1.26))
		}
		if twoStorey {
			hallW = 2.1
		}
		if main.Floors > 2 {
			hallW = 2*stairW + 1.3
		}
		tb := partT
		kind := wallPartition
		if main.Floors > 2 || twoStorey && k == 0 {
			tb, kind = h.st.tBearing, wallBearing
		}
		var hi hallInfo
		type zone struct {
			x0, x1 float64
			prog   []roomSpec
			sideA  bool
		}
		var zones []zone
		if k == 0 {
			h.hall = make([]hallInfo, main.Floors)
		}
		if k == 0 && Wn >= hallW+2*2.7+2*tb || k > 0 && len(h.hall[0].wallX) == 2 {
			// centre hall
			var xc float64
			if main.Floors > 2 {
				// Stack the bearing lines and leave a walkable central aisle.
				xc = 0
			} else if k == 0 {
				lo, hiX := ix0+2.7+tb+hallW/2, ix1-2.7-tb-hallW/2
				xc = snap(lerp(lo, hiX, h.rng.Range(0.3, 0.7)))
			} else {
				xc = (h.hall[0].x0 + h.hall[0].x1) / 2
			}
			hx0, hx1 := xc-hallW/2, xc+hallW/2
			hi = hallInfo{x0: hx0, x1: hx1, wallX: []float64{hx0 - tb/2, hx1 + tb/2}}
			a := zone{x0: ix0, x1: hx0 - tb, sideA: true}
			bz := zone{x0: hx1 + tb, x1: ix1}
			switch {
			case main.Floors > 2:
				// Room entrances are on the two landings, never on a flight.
				a.prog = []roomSpec{rsLiving, rsKitchen}
				bz.prog = []roomSpec{rsBedroom, rsBathroom}
			case k == 0 && twoStorey:
				a.prog = []roomSpec{rsLiving, rsKitchen}
				bz.prog = []roomSpec{rsDining, rsWC, rsUtility}
			case k > 0:
				a.prog = []roomSpec{rsBedroom, rsMaster}
				bz.prog = []roomSpec{rsBedroom2, rsBathroom, rsBedroom2}
			default:
				a.prog = []roomSpec{rsLiving, rsKitchen}
				bz.prog = []roomSpec{rsBedroom, rsBathroom, rsMaster}
			}
			if k == 0 && h.rng.Chance(0.5) || k > 0 && !h.hall[0].stairSideA {
				// mirror: side A on the high-x side
				a, bz = bz, a
				a.sideA, bz.sideA = true, false
				a.prog, bz.prog = bz.prog, a.prog
			}
			hi.stairSideA = a.x0 < hx0 // stair runs along the wall toward zone A
			zones = []zone{a, bz}
		} else {
			// side hall along the low-x or high-x exterior wall
			left := k == 0 && h.rng.Chance(0.5) || k > 0 && h.hall[0].x0 <= ix0+1e-9
			var z zone
			if left {
				hi = hallInfo{x0: ix0, x1: ix0 + hallW, wallX: []float64{ix0 + hallW + tb/2}}
				z = zone{x0: ix0 + hallW + tb, x1: ix1}
				hi.stairSideA = true // stair along the exterior wall (low x)
			} else {
				hi = hallInfo{x0: ix1 - hallW, x1: ix1, wallX: []float64{ix1 - hallW - tb/2}}
				z = zone{x0: ix0, x1: ix1 - hallW - tb}
				hi.stairSideA = false
			}
			switch {
			case k == 0 && twoStorey:
				z.prog = []roomSpec{rsLiving, rsWC, rsKitchen}
			case k > 0:
				z.prog = []roomSpec{rsBedroom, rsBathroom, rsMaster}
			default: // (narrow plans are always two-storey, see massing)
				z.prog = []roomSpec{rsLiving, rsBathroom, rsBedroom, rsKitchen}
			}
			zones = []zone{z}
		}
		if k == 0 && twoStorey {
			sx0 := hi.x0
			if !hi.stairSideA {
				sx0 = hi.x1 - stairW
			}
			zs := iz1 - entryLen
			if main.Floors > 2 {
				zs = stairRun / 2
			}
			b.stair = &stairSpec{x0: sx0, x1: sx0 + stairW, z0: zs - stairRun, z1: zs}
		}
		hi.room = len(b.Rooms)
		b.Rooms = append(b.Rooms, Room{Type: RoomHall, Storey: k, Mass: 0, X0: hi.x0, Z0: iz0, X1: hi.x1, Z1: iz1, Floor: floorY(k)})
		for _, x := range hi.wallX {
			h.walls = append(h.walls, wallLine{storey: k, axis: 1, c0: x - tb/2, c1: x + tb/2, a: iz0, b: iz1, kind: kind})
		}
		h.hall[k] = hi
		for _, z := range zones {
			h.slice(k, z.x0, z.x1, iz0, iz1, z.prog)
		}
	}
	// Wings and garage: one room per storey.
	for i := 1; i < len(b.Masses); i++ {
		m := b.Masses[i]
		for k := range m.Floors {
			x0, z0, x1, z1 := h.interior(i, k)
			t := RoomFamily
			switch {
			case m.Role == roleGarage:
				t = RoomGarage
			case k > 0:
				t = RoomBedroom
			case h.rng.Chance(0.3) || (x1-x0)*(z1-z0) < 10:
				t = RoomStudy
			}
			b.Rooms = append(b.Rooms, Room{Type: t, Storey: k, Mass: i, X0: x0, Z0: z0, X1: x1, Z1: z1, Floor: floorY(k)})
		}
	}
}

// slice divides the zone x0..x1 × z0..z1 into rooms front (high z) to back
// along Z with partitions between them, honouring minimum lengths.
func (h *house) slice(k int, x0, x1, z0, z1 float64, prog []roomSpec) {
	prog = slices.Clone(prog)
	for i := range prog {
		if h.connected && prog[i].t == RoomBathroom {
			// Compact wet room. Keep the existing minimum floor area.
			prog[i].min, prog[i].weight = 1.8, 0.15
		}
		prog[i].min = math.Max(prog[i].min, prog[i].area/(x1-x0))
	}
	for len(prog) > 1 {
		var minSum float64
		for _, r := range prog {
			minSum += r.min
		}
		if minSum+float64(len(prog)-1)*partT <= z1-z0 {
			break
		}
		worst := -1
		for i, r := range prog {
			if r.prio < 9 && (worst < 0 || r.prio < prog[worst].prio) {
				worst = i
			}
		}
		if worst < 0 {
			break // only essential rooms left: they share what there is
		}
		prog = slices.Delete(prog, worst, worst+1)
	}
	avail := z1 - z0 - float64(len(prog)-1)*partT
	lens := make([]float64, len(prog))
	w := make([]float64, len(prog))
	for i, r := range prog {
		w[i] = r.weight * h.rng.Range(0.85, 1.15)
	}
	fixed := make([]bool, len(prog))
	for iter := 0; iter < len(prog); iter++ {
		var free, freeW float64
		free = avail
		for i := range prog {
			if fixed[i] {
				free -= lens[i]
			} else {
				freeW += w[i]
			}
		}
		changed := false
		for i, r := range prog {
			if fixed[i] {
				continue
			}
			lens[i] = free * w[i] / freeW
			if lens[i] < r.min {
				lens[i], fixed[i], changed = r.min, true, true
			}
		}
		if !changed {
			break
		}
	}
	var tot, minSum float64
	for i, r := range prog {
		tot += lens[i]
		minSum += r.min
	}
	if !(tot <= avail+1e-9) { // essential rooms only, squeezed: share pro rata
		for i, r := range prog {
			lens[i] = avail * r.min / minSum
		}
	}
	z := z1
	for i, r := range prog {
		zb := z - lens[i]
		if i == len(prog)-1 {
			zb = z0
		}
		zb = snap(zb)
		if i == len(prog)-1 {
			zb = z0
		}
		h.b.Rooms = append(h.b.Rooms, Room{Type: r.t, Storey: k, Mass: 0, X0: x0, Z0: zb, X1: x1, Z1: z, Floor: floorY(k)})
		if i < len(prog)-1 {
			h.walls = append(h.walls, wallLine{storey: k, axis: 0, c0: zb - partT, c1: zb, a: x0, b: x1, kind: wallPartition})
		}
		z = zb - partT
	}
}
