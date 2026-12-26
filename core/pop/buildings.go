package pop

import (
	"math"
	"slices"
	"sync"

	"ultrareal/core/settle"
)

// buildingIndex answers "is this point inside a building footprint".
type buildingIndex struct {
	blds []*settle.Building
	grid map[[2]int32][]int32
}

const bixCell = 16.0

func newBuildingIndex(blds []*settle.Building) *buildingIndex {
	x := &buildingIndex{blds: blds, grid: map[[2]int32][]int32{}}
	for i, b := range blds {
		r := math.Hypot(b.HalfW, b.HalfD) + 2
		x0, x1 := int32(math.Floor((b.Origin[0]-r)/bixCell)), int32(math.Floor((b.Origin[0]+r)/bixCell))
		z0, z1 := int32(math.Floor((b.Origin[2]-r)/bixCell)), int32(math.Floor((b.Origin[2]+r)/bixCell))
		for cx := x0; cx <= x1; cx++ {
			for cz := z0; cz <= z1; cz++ {
				k := [2]int32{cx, cz}
				x.grid[k] = append(x.grid[k], int32(i))
			}
		}
	}
	return x
}

// at returns the building whose footprint (blocks grown by pad) contains
// (x, z), or -1.
func (x *buildingIndex) at(wx, wz, pad float64) int {
	for _, i := range x.grid[[2]int32{int32(math.Floor(wx / bixCell)), int32(math.Floor(wz / bixCell))}] {
		b := x.blds[i]
		lx, lz := worldToLocal(b.Origin, b.Yaw, wx, wz)
		if math.Abs(lx) > b.HalfW+pad+1 || math.Abs(lz) > b.HalfD+pad+1 {
			continue
		}
		for _, m := range b.Masses {
			if lx > m.X0-pad && lx < m.X1+pad && lz > m.Z0-pad && lz < m.Z1+pad {
				return int(i)
			}
		}
	}
	return -1
}

func (x *buildingIndex) inside(wx, wz, pad float64) bool { return x.at(wx, wz, pad) >= 0 }

// entrance is the door residents use, in building-local coordinates.
type entrance struct {
	door    int
	room    int
	inside  [3]float64 // in the entrance room, on its floor
	outside [3]float64 // in front of the door (y unused: outdoor ground)
}

// entranceOf picks the front door (else another exterior pedestrian door).
func entranceOf(b *settle.Building) (entrance, bool) {
	best := -1
	for i, d := range b.Doors {
		if d.RoomB >= 0 || d.RoomA < 0 || d.Kind == settle.DoorGarage || d.Storey != 0 {
			continue
		}
		if best < 0 || (d.Kind == settle.DoorFront && b.Doors[best].Kind != settle.DoorFront) {
			best = i
		}
	}
	if best < 0 {
		return entrance{}, false
	}
	d := b.Doors[best]
	r := b.Rooms[d.RoomA]
	c, n := doorFrame(d, r)
	in := pointInRoom(c, n, -1, r)
	out := [3]float64{c[0] + n[0]*(0.25+doorOutside), r.Floor, c[2] + n[2]*(0.25+doorOutside)}
	return entrance{door: best, room: d.RoomA, inside: in, outside: out}, true
}

// doorFrame returns the door's centre (local, y = room floor) and the unit
// normal of its wall pointing out of room r.
func doorFrame(d settle.Door, r settle.Room) (c, n [3]float64) {
	m := (d.A + d.B) / 2
	if d.Axis == 0 { // wall along X at z = Line
		c = [3]float64{m, r.Floor, d.Line}
		n = [3]float64{0, 0, 1}
		if d.Line < (r.Z0+r.Z1)/2 {
			n[2] = -1
		}
	} else {
		c = [3]float64{d.Line, r.Floor, m}
		n = [3]float64{1, 0, 0}
		if d.Line < (r.X0+r.X1)/2 {
			n[0] = -1
		}
	}
	return c, n
}

// pointInRoom moves door centre c along normal n (sign: -1 into the room
// the normal points out of) to 0.35 m inside room r's clear interior.
func pointInRoom(c, n [3]float64, sign float64, r settle.Room) [3]float64 {
	p := c
	p[1] = r.Floor
	const in = 0.35
	if n[0] != 0 {
		if n[0]*sign < 0 { // moving toward -x: the room lies below the wall
			p[0] = r.X1 - in
		} else {
			p[0] = r.X0 + in
		}
		p[2] = clamp(p[2], r.Z0+in, r.Z1-in)
	} else {
		if n[2]*sign < 0 {
			p[2] = r.Z1 - in
		} else {
			p[2] = r.Z0 + in
		}
		p[0] = clamp(p[0], r.X0+in, r.X1-in)
	}
	return p
}

func clamp(x, lo, hi float64) float64 {
	if lo > hi {
		return (lo + hi) / 2
	}
	return math.Max(lo, math.Min(hi, x))
}

// spotKind classifies indoor spots.
type spotKind uint8

const (
	spotBed spotKind = iota
	spotSeat
	spotDesk
	spotStand
)

// spot is a place inside a building where a person sleeps, sits or stands.
type spot struct {
	pos     vec3
	heading float64
	kind    spotKind
	room    int16
	storey  int8
	roomTyp settle.RoomType
}

// route is the walk from a spot to the outside of the entrance: world
// points, the room each point lies in (-1 outside) and lengths.
type route struct {
	pl   polyline
	room []int16 // room of each point (-1 outside)
	seg  []int16 // room of the segment ending at each point (seg[0] unused)
}

// newRoute tags every segment with a room: the room both ends share, the
// lower room on a stair flight, the inner room through a doorway.
func newRoute(pts []vec3, rooms []int16) route {
	seg := make([]int16, len(pts))
	for i := 1; i < len(pts); i++ {
		a, b := rooms[i-1], rooms[i]
		switch {
		case b < 0:
			seg[i] = a
		case a < 0:
			seg[i] = b
		case pts[i][1] < pts[i-1][1]-0.5:
			seg[i] = b
		default:
			seg[i] = a
		}
	}
	if len(pts) > 0 {
		seg[0] = rooms[0]
	}
	return route{pl: newPolyline(pts), room: rooms, seg: seg}
}

// segRoom returns the room of the segment ending at point i.
func (r *route) segRoom(i int) int16 { return r.seg[i] }

// memberSpots are the spot indices a resident uses at home.
type memberSpots struct {
	bed, kitchen, living, desk int16
	deskWork                   bool // desk is a real desk (else a kitchen seat)
}

// indoor is the lazily computed interior model of one building.
type indoor struct {
	adjacent map[[2]int16]*route // (spot, adjoining room) -> approach to shared door
	consult  int16               // first of two face-to-face positions, or -1
	spots    []spot
	routes   []route
	members  []memberSpots // per household member
	guests   []int16       // spots offered to visitors
}

// interiorCache computes indoor models on first use.
type interiorCache struct {
	roles []string
	blds  []*settle.Building
	doorP []vec3 // outdoor door node position per building
	once  []sync.Once
	data  []*indoor
	occ   func(bi int) (n int, couple bool) // household size of building bi
}

func newInteriorCache(blds []*settle.Building, g *Graph, occ func(int) (int, bool)) *interiorCache {
	c := &interiorCache{blds: blds, doorP: make([]vec3, len(blds)), once: make([]sync.Once, len(blds)), data: make([]*indoor, len(blds)), occ: occ}
	for i := range blds {
		if d := g.door[i]; d >= 0 {
			c.doorP[i] = g.pos[d]
		}
	}
	return c
}

// get returns building bi's interior model (nil if it has no entrance).
func (c *interiorCache) get(bi int) *indoor {
	c.once[bi].Do(func() {
		n, couple := c.occ(bi)
		c.data[bi] = buildIndoor(c.blds[bi], c.doorP[bi], n, couple, c.roles[bi] == clinic)
	})
	return c.data[bi]
}

type transition struct {
	parent      int
	inChild, in [3]float64 // local points in the child room and in the parent room
}

func buildIndoor(b *settle.Building, doorOut vec3, nMembers int, couple, isClinic bool) *indoor {
	e, ok := entranceOf(b)
	if !ok {
		return nil
	}
	w := func(p [3]float64) vec3 { return localToWorld(b.Origin, b.Yaw, p[0], p[1], p[2]) }
	interior, _ := b.Interior()
	// Room graph: interior doors and the stair.
	type link struct {
		a, b   int
		pa, pb [3]float64
	}
	var links []link
	for _, d := range b.Doors {
		if d.RoomA < 0 || d.RoomB < 0 {
			continue
		}
		ra, rb := b.Rooms[d.RoomA], b.Rooms[d.RoomB]
		c, n := doorFrame(d, ra)
		links = append(links, link{d.RoomA, d.RoomB, pointInRoom(c, n, -1, ra), pointInRoom(c, n, 1, rb)})
	}
	for i := range interior {
		st := &interior[i]
		if st.Kind != settle.KindStair {
			continue
		}
		// A flight connects exactly two adjacent levels. Switchbacks
		// reverse direction on alternate storeys.
		z0, z1 := st.Pos[2]-st.Size[0]/2, st.Pos[2]+st.Size[0]/2
		foot := [3]float64{st.Pos[0], 0, z1}
		landing := 0.4
		top := [3]float64{st.Pos[0], 0, z0}
		if st.Yaw < 0 {
			foot, top = top, foot
			landing = -landing
		}
		// Probe beyond each flight but keep the incline on the stair mesh.
		fr := roomAt(b, st.Storey, foot[0], foot[2]+landing)
		tr := roomAt(b, st.Storey+1, top[0], top[2]-landing)
		if fr < 0 || tr < 0 {
			continue
		}
		foot[1], top[1] = b.Rooms[fr].Floor, b.Rooms[tr].Floor
		links = append(links, link{fr, tr, foot, top})
	}
	par := make([]transition, len(b.Rooms))
	seen := make([]bool, len(b.Rooms))
	seen[e.room] = true
	par[e.room].parent = -1
	queue := []int{e.room}
	for len(queue) > 0 {
		r := queue[0]
		queue = queue[1:]
		for _, l := range links {
			switch {
			case l.a == r && !seen[l.b]:
				seen[l.b] = true
				par[l.b] = transition{parent: r, inChild: l.pb, in: l.pa}
				queue = append(queue, l.b)
			case l.b == r && !seen[l.a]:
				seen[l.a] = true
				par[l.a] = transition{parent: r, inChild: l.pa, in: l.pb}
				queue = append(queue, l.a)
			}
		}
	}
	in := &indoor{consult: -1}
	addSpot := func(local [3]float64, h float64, k spotKind, room int) {
		if room < 0 || !seen[room] {
			return
		}
		r := b.Rooms[room]
		local[0] = clamp(local[0], r.X0+0.3, r.X1-0.3)
		local[2] = clamp(local[2], r.Z0+0.3, r.Z1-0.3)
		in.spots = append(in.spots, spot{pos: w(local), heading: wrapAngle(h + b.Yaw), kind: k, room: int16(room), storey: int8(r.Storey), roomTyp: r.Type})
	}
	var beds, kitchenSeats, livingSeats, desks, stands []int16
	idx := func() int16 { return int16(len(in.spots) - 1) }
	for i := range interior {
		c := &interior[i]
		if c.Room < 0 || c.Room >= len(b.Rooms) {
			continue
		}
		r := b.Rooms[c.Room]
		top := c.Pos[1] + c.Size[1]/2
		switch c.Kind {
		case settle.KindBed:
			long, perp, wide := axes(c)
			n := 1
			if wide > 1.2 {
				n = 2
			}
			for s := range n {
				off := 0.0
				if n == 2 {
					off = 0.35 * float64(2*s-1)
				}
				before := len(in.spots)
				addSpot([3]float64{c.Pos[0] + perp[0]*off, top, c.Pos[2] + perp[1]*off}, math.Atan2(long[0], long[1]), spotBed, c.Room)
				if len(in.spots) > before {
					beds = append(beds, idx())
				}
			}
		case settle.KindChair, settle.KindSofa:
			seats := 1
			if c.Kind == settle.KindSofa && math.Max(c.Size[0], c.Size[2]) > 1.6 {
				seats = 2
			}
			h := math.Atan2((r.X0+r.X1)/2-c.Pos[0], (r.Z0+r.Z1)/2-c.Pos[2]) // face the room centre
			for s := range seats {
				off := 0.0
				if seats == 2 {
					off = 0.45 * float64(2*s-1)
				}
				long, _, _ := axes(c)
				lx, lz := c.Pos[0]+long[0]*off, c.Pos[2]+long[1]*off
				before := len(in.spots)
				addSpot([3]float64{lx, r.Floor + 0.45, lz}, h, spotSeat, c.Room)
				if len(in.spots) == before {
					continue
				}
				switch r.Type {
				case settle.RoomKitchen, settle.RoomDining:
					kitchenSeats = append(kitchenSeats, idx())
				case settle.RoomLiving, settle.RoomFamily:
					livingSeats = append(livingSeats, idx())
				case settle.RoomStudy:
					in.spots[len(in.spots)-1].kind = spotDesk
					desks = append(desks, idx())
				}
			}
		}
	}
	for ri, r := range b.Rooms {
		switch r.Type {
		case settle.RoomKitchen, settle.RoomLiving, settle.RoomHall:
			before := len(in.spots)
			addSpot([3]float64{(r.X0 + r.X1) / 2, r.Floor, (r.Z0 + r.Z1) / 2}, 0, spotStand, ri)
			if len(in.spots) > before {
				stands = append(stands, idx())
			}
		}
	}
	if len(in.spots) == 0 {
		return nil
	}
	if isClinic {
		if room, p, q, ok := consultRoom(b, interior, e.room, seen, par); ok {
			a, _ := heading(p, q)
			in.consult = int16(len(in.spots))
			addSpot(p, a, spotStand, room)
			addSpot(q, a+math.Pi, spotStand, room)
		}
	}
	// Routes from every spot to the outside of the entrance.
	in.routes = make([]route, len(in.spots))
	for si := range in.spots {
		sp := &in.spots[si]
		pts := []vec3{sp.pos}
		rooms := []int16{sp.room}
		// The sides of a mid-rise hall are occupied by flights and slab
		// openings. Cross the hall at a landing, walk lengthwise in its aisle.
		aisle := func(r int, dst [3]float64) {
			if b.Floors <= 2 || b.Rooms[r].Type != settle.RoomHall {
				return
			}
			src := pts[len(pts)-1]
			x, z := worldToLocal(b.Origin, b.Yaw, src[0], src[2])
			if math.Abs(z-dst[2]) < 1e-6 {
				return
			}
			if math.Abs(x) > 1e-6 {
				pts = append(pts, w([3]float64{0, dst[1], z}))
				rooms = append(rooms, int16(r))
			}
			if math.Abs(dst[0]) > 1e-6 {
				pts = append(pts, w([3]float64{0, dst[1], dst[2]}))
				rooms = append(rooms, int16(r))
			}
		}
		for r := int(sp.room); r != e.room; r = par[r].parent {
			t := par[r]
			aisle(r, t.inChild)
			pts = append(pts, w(t.inChild), w(t.in))
			rooms = append(rooms, int16(r), int16(t.parent))
		}
		aisle(e.room, e.inside)
		pts = append(pts, w(e.inside), doorOut)
		rooms = append(rooms, int16(e.room), -1)
		// A seat/bed anchor is the furniture top. Finish standing up
		// within one step instead of gliding down across the entire room.
		const step = 0.45
		if d := sp.pos.distXZ(pts[1]); sp.kind != spotStand && d > step {
			p := sp.pos.lerp(pts[1], step/d)
			p[1] = b.Origin[1] + b.Rooms[sp.room].Floor
			pts = slices.Insert(pts, 1, p)
			rooms = slices.Insert(rooms, 1, sp.room)
		}
		in.routes[si] = newRoute(pts, rooms)
	}
	in.adjoining(b, interior, par)
	// Assignments.
	pick := func(list []int16, k int) int16 {
		if len(list) == 0 {
			return -1
		}
		return list[k%len(list)]
	}
	firstOf := func(lists ...[]int16) []int16 {
		for _, l := range lists {
			if len(l) > 0 {
				return l
			}
		}
		return nil
	}
	// Bed order: master bedroom first; couples share the first double bed.
	slices.SortStableFunc(beds, func(a, c int16) int {
		ma, mc := in.spots[a].roomTyp == settle.RoomMaster, in.spots[c].roomTyp == settle.RoomMaster
		switch {
		case ma && !mc:
			return -1
		case mc && !ma:
			return 1
		}
		return 0
	})
	var bedSlots []int16
	if couple && len(beds) >= 2 && in.spots[beds[0]].room == in.spots[beds[1]].room {
		bedSlots = append(bedSlots, beds[0], beds[1])
		beds = beds[2:]
	}
	// One person per bed first, then the second half of double beds.
	var second []int16
	for i, s := range beds {
		if i > 0 && in.spots[beds[i-1]].room == in.spots[s].room && in.spots[beds[i-1]].pos.dist(in.spots[s].pos) < 0.8 {
			second = append(second, s)
			continue
		}
		bedSlots = append(bedSlots, s)
	}
	bedSlots = append(bedSlots, second...)
	sleepFallback := firstOf(livingSeats, stands)
	kitchen := firstOf(kitchenSeats, stands)
	living := firstOf(livingSeats, stands)
	in.members = make([]memberSpots, nMembers)
	for m := range in.members {
		ms := memberSpots{bed: -1}
		if m < len(bedSlots) {
			ms.bed = bedSlots[m]
		} else {
			ms.bed = pick(sleepFallback, m)
		}
		ms.kitchen = pick(kitchen, m)
		ms.living = pick(living, m)
		if len(desks) > 0 {
			ms.desk, ms.deskWork = desks[m%len(desks)], true
		} else {
			ms.desk = ms.kitchen
		}
		in.members[m] = ms
	}
	in.guests = living
	return in
}

// axes returns the horizontal unit vectors (local x, z) of a component's
// long and short axis and its short extent.
func axes(c *settle.Component) (long, perp [2]float64, short float64) {
	sy, cy := math.Sincos(c.Yaw)
	xdir, zdir := [2]float64{cy, -sy}, [2]float64{sy, cy}
	if c.Size[0] >= c.Size[2] {
		return xdir, zdir, c.Size[2]
	}
	return zdir, xdir, c.Size[0]
}

// roomAt returns the room of storey k containing local (x, z), or -1.
func roomAt(b *settle.Building, k int, x, z float64) int {
	for i, r := range b.Rooms {
		if r.Storey == k && x > r.X0 && x < r.X1 && z > r.Z0 && z < r.Z1 {
			return i
		}
	}
	return -1
}

// indoorLeg describes the walk between two spots of one building: the
// first iA+1 points of route A, a straight connector inside their common
// room, then route B backwards from point iB.
type indoorLeg struct {
	a, b   *route
	iA, iB int
	conn   float64 // connector length
}

func (in *indoor) leg(sa, sb int16) indoorLeg {
	ra, rb := &in.routes[sa], &in.routes[sb]
	// First room along A's route that B's route passes through too.
	iA, iB := len(ra.room)-1, len(rb.room)-1
	found := false
	for i := 0; i < len(ra.room) && !found; i++ {
		for j := len(rb.room) - 1; j >= 0; j-- {
			if ra.room[i] == rb.room[j] {
				iA, iB, found = i, j, true
				break
			}
		}
	}
	// Last point of A's route still in that room.
	for iA+1 < len(ra.room) && ra.room[iA+1] == ra.room[iA] {
		iA++
	}
	via := indoorLeg{a: ra, b: rb, iA: iA, iB: iB, conn: ra.pl.pts[iA].dist(rb.pl.pts[iB])}
	if in.adjacent != nil {
		a := in.adjacent[[2]int16{sa, rb.room[0]}]
		b := in.adjacent[[2]int16{sb, ra.room[0]}]
		if a != nil && b != nil {
			i, j := len(a.room)-1, len(b.room)-1
			direct := indoorLeg{a: a, b: b, iA: i, iB: j, conn: a.pl.pts[i].dist(b.pl.pts[j])}
			if direct.length() < via.length() {
				return direct
			}
		}
	}
	return via
}

func (l *indoorLeg) length() float64 { return l.a.pl.cum[l.iA] + l.conn + l.b.pl.cum[l.iB] }

// at returns the position, heading and room at arc length s.
func (l *indoorLeg) at(s float64) (vec3, float64, bool, int16) {
	la := l.a.pl.cum[l.iA]
	switch {
	case s <= la:
		p, i := l.a.pl.at(s)
		h, ok := l.a.pl.headingAt(i, false)
		return p, h, ok, l.a.segRoom(i)
	case s <= la+l.conn:
		pa, pb := l.a.pl.pts[l.iA], l.b.pl.pts[l.iB]
		t := 0.0
		if l.conn > 0 {
			t = (s - la) / l.conn
		}
		h, ok := heading(pa, pb)
		return pa.lerp(pb, t), h, ok, l.a.room[l.iA]
	default:
		sb := l.b.pl.cum[l.iB] - (s - la - l.conn)
		p, i := l.b.pl.at(sb)
		h, ok := l.b.pl.headingAt(i, true)
		return p, h, ok, l.b.segRoom(i)
	}
}
