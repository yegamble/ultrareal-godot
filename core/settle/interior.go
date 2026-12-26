package settle

import (
	"math"
	"slices"

	"ultrareal/core/material"
	"ultrareal/core/structure"
)

// Interior generates the interior components of the building (protocol
// tail, flag Interior): non-bearing partitions with their doors, interior
// door leaves, the stair, furniture and fixtures, with support links (which
// may reference exterior components). Component i of the result has index
// len(b.Components)+i. The result is a pure function of the building and is
// regenerated on every call.
func (b *Building) Interior() ([]Component, []Link) {
	head := len(b.Components)
	e := &emitter{comps: slices.Clone(b.Components)}
	piers := make([][2]int, len(b.Doors))
	for i := range piers {
		piers[i] = [2]int{-1, -1}
	}
	all := func(Door) bool { return true }
	for i := range b.walls {
		b.emitWall(e, &b.walls[i], all, piers, true)
	}
	// Leaves of interior doors set in exterior / bearing walls.
	for di, d := range b.Doors {
		p := b.doorPiers[di]
		if isExteriorDoor(d) || (p[0] < 0 && p[1] < 0) {
			continue
		}
		li := e.add(doorLeaf(d, true))
		e.link(p[0], li, structure.Attached)
		e.link(p[1], li, structure.Attached)
	}
	for k := 0; b.stair != nil && k+1 < int(b.Floors); k++ {
		st := b.flight(k)
		yaw, landing := math.Pi/2, st.z0
		if k%2 != 0 {
			yaw, landing = -yaw, st.z1
		}
		c := Component{Kind: KindStair, Material: material.Timber, Flags: FlagInterior, Storey: k, Room: b.roomAt(k, (st.x0+st.x1)/2, (st.z0+st.z1)/2),
			Pos:  [3]float64{(st.x0 + st.x1) / 2, floorY(k) + storeyH/2, (st.z0 + st.z1) / 2},
			Yaw:  yaw,
			Size: [3]float64{st.z1 - st.z0, storeyH, st.x1 - st.x0}, Class: structure.Payload}
		c.Mass = c.Size[0] * c.Size[1] * c.Size[2] * material.MustGet(material.Timber).Density * 0.05
		si := e.add(c)
		for i := range head { // hangs from the trimmer of the floor above
			hc := &e.comps[i]
			edge := hc.Max()[2]
			if k%2 != 0 {
				edge = hc.Min()[2]
			}
			if hc.Kind == KindFloorSlab && hc.Storey == k+1 && math.Abs(edge-landing) < 1e-6 && hc.Min()[0] < st.x1 && hc.Max()[0] > st.x0 {
				e.link(i, si, structure.Attached)
			}
		}
	}
	rng := newRand(derive(b.seed, domInterior, int64(b.Lot)))
	for ri := range b.Rooms {
		b.furnish(e, ri, rng)
	}
	links := stackLinks(e.comps, head, e.links)
	return e.comps[head:], links
}

// AllComponents returns the head and, with detail, the interior tail
// appended, plus the links of the returned set.
func (b *Building) AllComponents(detail bool) ([]Component, []Link) {
	if !detail {
		return b.Components, b.Links
	}
	tail, tl := b.Interior()
	comps := append(slices.Clone(b.Components), tail...)
	return comps, append(slices.Clone(b.Links), tl...)
}

// LegacyStarts maps the component indices of gen_version 3 (top ceilings
// and gable roofs in one piece) onto this layout, interior included:
// component o of version 3 is now components [s[o], s[o+1]) (one
// component, or the sections it was cut into). Nothing else moved: the
// sections take the place of the whole and every other component keeps
// its order.
func (b *Building) LegacyStarts() []int32 {
	comps, _ := b.AllComponents(true)
	s := make([]int32, 0, len(comps)+1)
	for i := range comps {
		if comps[i].Part == 0 {
			s = append(s, int32(i))
		}
	}
	return append(s, int32(len(comps)))
}

// StructureModel builds the structural graph of the building (with or
// without its interior) for package structure.
func (b *Building) StructureModel(detail bool, gravity float64) (*structure.Model, error) {
	comps, links := b.AllComponents(detail)
	el := make([]structure.Element, len(comps))
	for i, c := range comps {
		el[i] = structure.Element{Class: c.Class, Material: c.Material, Center: c.Pos, Yaw: c.Yaw, Size: c.Size,
			Mass: c.Mass, SectionFactor: c.Section, Depth: c.Depth, Span: c.Span,
			// Stud partitions are held upright by the ceiling / floor
			// they touch, door leaves and window frames by their jambs;
			// none of them stands on its own.
			Braced: c.Kind == KindPartition || c.Kind == KindDoor || c.Kind == KindWindowFrame}
	}
	// Sections of one ceiling or roof form a structural group (first
	// section's index + 1), so short holes are bridged as for the whole.
	for i := range comps {
		if comps[i].Part > 0 {
			g := int32(i - comps[i].Part + 1)
			el[i].Group, el[i-comps[i].Part].Group = g, g
		}
	}
	sl := make([]structure.Link, len(links), len(links)+8)
	for i, l := range links {
		sl[i] = structure.Link{Supporter: int32(l.A), Supported: int32(l.B), Kind: l.Kind}
	}
	return structure.NewModel(el, braceLinks(comps, sl), gravity)
}

// braceLinks adds a Brace link from every stud partition to each floor or
// ceiling slab resting on its top: the slab holds the partition upright
// (structure only; the wire links are unchanged).
func braceLinks(comps []Component, sl []structure.Link) []structure.Link {
	for p := range comps {
		if comps[p].Kind != KindPartition {
			continue
		}
		top := comps[p].Max()[1]
		for s := range comps {
			if comps[s].Kind == KindFloorSlab && math.Abs(comps[s].Min()[1]-top) < 1e-3 && overlapXZ(&comps[p], &comps[s]) > 1e-4 {
				sl = append(sl, structure.Link{Supporter: int32(p), Supported: int32(s), Kind: structure.Brace})
			}
		}
	}
	return sl
}

func (b *Building) roomAt(k int, x, z float64) int {
	for i, r := range b.Rooms {
		if r.Storey == k && x >= r.X0-1e-6 && x <= r.X1+1e-6 && z >= r.Z0-1e-6 && z <= r.Z1+1e-6 {
			return i
		}
	}
	return -1
}

// rect is an axis-aligned floor rectangle.
type rect struct{ x0, z0, x1, z1 float64 }

func (a rect) hits(b rect) bool {
	const eps = 1e-6
	return a.x0 < b.x1-eps && b.x0 < a.x1-eps && a.z0 < b.z1-eps && b.z0 < a.z1-eps
}

// placer packs furniture into one room.
type placer struct {
	r       Room
	rng     *rng
	blocked []rect // circulation that must stay free (door swings, stair)
	placed  []rect // furniture footprints
	clear   []rect // use space in front of furniture
	windows [4][]Window
}

// noFurniture reports whether q (a use/circulation strip) is clear of
// placed furniture; it may overlap door swings and other clear strips.
func (p *placer) noFurniture(q rect) bool {
	for _, o := range p.placed {
		if q.hits(o) {
			return false
		}
	}
	return true
}

func (p *placer) free(q rect, withClear bool) bool {
	if q.x0 < p.r.X0-1e-6 || q.z0 < p.r.Z0-1e-6 || q.x1 > p.r.X1+1e-6 || q.z1 > p.r.Z1+1e-6 {
		return false
	}
	for _, s := range [][]rect{p.blocked, p.placed} {
		for _, o := range s {
			if q.hits(o) {
				return false
			}
		}
	}
	if withClear {
		for _, o := range p.clear {
			if q.hits(o) {
				return false
			}
		}
	}
	return true
}

// item is something to place against a wall.
type item struct {
	w, d, h float64 // width along the wall, depth into the room, height
	clear   float64 // free depth needed in front
}

// wallSpot finds a position for it against a wall: sides in the given order
// (nil = all, longest first), scanning along each wall from a random start.
// It returns the footprint, the side and the facing yaw.
func (p *placer) wallSpot(it item, sides []side) (rect, side, float64, bool) {
	r := p.r
	if sides == nil {
		sides = []side{sideBack, sideRight, sideFront, sideLeft}
		slices.SortStableFunc(sides, func(a, b side) int {
			la, lb := sideLen(r, a), sideLen(r, b)
			switch {
			case la > lb:
				return -1
			case la < lb:
				return 1
			}
			return 0
		})
	}
	for _, s := range sides {
		L := sideLen(r, s)
		n := int((L - it.w) / 0.05)
		if n < 0 {
			continue
		}
		start := p.rng.Intn(n + 1)
		for k := 0; k <= n; k++ {
			u := float64((start+k)%(n+1)) * 0.05
			q, front := wallRect(r, s, u, it.w, it.d, it.clear)
			if !p.free(q, true) {
				continue
			}
			if it.clear > 0 && !p.noFurniture(clip(front, r)) {
				continue
			}
			if p.coversWindow(s, q, it.h) {
				continue
			}
			return q, s, facing(s), true
		}
	}
	return rect{}, 0, 0, false
}

// coversWindow reports whether furniture of height h at q on side s would
// stand in front of a window whose sill is below its top.
func (p *placer) coversWindow(s side, q rect, h float64) bool {
	for _, w := range p.windows[s] {
		a, b := q.x0, q.x1
		if s == sideLeft || s == sideRight {
			a, b = q.z0, q.z1
		}
		if a < w.B+0.05 && b > w.A-0.05 && h > w.Sill-0.03 {
			return true
		}
	}
	return false
}

func sideLen(r Room, s side) float64 {
	if s == sideBack || s == sideFront {
		return r.X1 - r.X0
	}
	return r.Z1 - r.Z0
}

func facing(s side) float64 {
	switch s {
	case sideBack:
		return 0 // faces +Z
	case sideFront:
		return math.Pi
	case sideLeft:
		return math.Pi / 2
	default:
		return -math.Pi / 2
	}
}

// wallRect returns the footprint of an item against side s at offset u
// along the wall, and the clearance rectangle in front of it.
func wallRect(r Room, s side, u, w, d, c float64) (rect, rect) {
	switch s {
	case sideBack:
		x := r.X0 + u
		return rect{x, r.Z0, x + w, r.Z0 + d}, rect{x, r.Z0 + d, x + w, r.Z0 + d + c}
	case sideFront:
		x := r.X1 - u - w
		return rect{x, r.Z1 - d, x + w, r.Z1}, rect{x, r.Z1 - d - c, x + w, r.Z1 - d}
	case sideLeft:
		z := r.Z1 - u - w
		return rect{r.X0, z, r.X0 + d, z + w}, rect{r.X0 + d, z, r.X0 + d + c, z + w}
	default:
		z := r.Z0 + u
		return rect{r.X1 - d, z, r.X1, z + w}, rect{r.X1 - d - c, z, r.X1 - d, z + w}
	}
}

func clip(q rect, r Room) rect {
	return rect{math.Max(q.x0, r.X0), math.Max(q.z0, r.Z0), math.Min(q.x1, r.X1), math.Min(q.z1, r.Z1)}
}

// furniture catalogue: kind, material, width, depth, height, mass (kg).
type furn struct {
	kind    ComponentKind
	mat     material.ID
	w, d, h float64
	mass    float64
}

var (
	fDoubleBed  = furn{KindBed, material.Fabric, 1.6, 2.1, 0.55, 75}
	fKingBed    = furn{KindBed, material.Fabric, 1.8, 2.1, 0.55, 90}
	fSingleBed  = furn{KindBed, material.Fabric, 0.95, 2.05, 0.5, 40}
	fNightstand = furn{KindCabinet, material.Timber, 0.45, 0.4, 0.55, 12}
	fWardrobe   = furn{KindCabinet, material.Timber, 1.2, 0.6, 2.0, 70}
	fDresser    = furn{KindCabinet, material.Timber, 1.0, 0.5, 0.85, 40}
	fDesk       = furn{KindTable, material.Timber, 1.2, 0.6, 0.75, 25}
	fChair      = furn{KindChair, material.Timber, 0.45, 0.45, 0.9, 6}
	fSofa       = furn{KindSofa, material.Fabric, 2.1, 0.9, 0.85, 55}
	fArmchair   = furn{KindSofa, material.Fabric, 0.85, 0.85, 0.9, 28}
	fCoffee     = furn{KindTable, material.Timber, 1.1, 0.6, 0.45, 15}
	fTVUnit     = furn{KindCabinet, material.Timber, 1.6, 0.45, 0.55, 35}
	fBookshelf  = furn{KindCabinet, material.Timber, 0.9, 0.35, 1.9, 35}
	fDining6    = furn{KindTable, material.Timber, 1.6, 0.9, 0.75, 40}
	fDining4    = furn{KindTable, material.Timber, 1.2, 0.8, 0.75, 30}
	fSideboard  = furn{KindCabinet, material.Timber, 1.4, 0.45, 0.85, 45}
	fFridge     = furn{KindFixture, material.MetalSheet, 0.7, 0.7, 1.85, 75}
	fSink       = furn{KindFixture, material.MetalSheet, 0.8, 0.6, 0.9, 35}
	fStove      = furn{KindFixture, material.MetalSheet, 0.6, 0.6, 0.9, 50}
	fCounter    = furn{KindCabinet, material.Timber, 0.6, 0.6, 0.9, 30}
	fBathtub    = furn{KindFixture, material.Ceramic, 1.7, 0.75, 0.55, 60}
	fShower     = furn{KindFixture, material.Ceramic, 0.9, 0.9, 2.0, 45}
	fToilet     = furn{KindFixture, material.Ceramic, 0.4, 0.7, 0.8, 25}
	fBasin      = furn{KindFixture, material.Ceramic, 0.6, 0.45, 0.85, 25}
	fSmallBasin = furn{KindFixture, material.Ceramic, 0.45, 0.35, 0.85, 15}
	fWasher     = furn{KindFixture, material.MetalSheet, 0.6, 0.6, 0.85, 70}
	fDryer      = furn{KindFixture, material.MetalSheet, 0.6, 0.6, 0.85, 40}
	fShoeCab    = furn{KindCabinet, material.Timber, 0.8, 0.35, 0.9, 15}
	fWorkbench  = furn{KindTable, material.Timber, 1.8, 0.7, 0.9, 50}
	fShelving   = furn{KindCabinet, material.Steel, 1.2, 0.45, 1.8, 25}
)

// furnish places the room's furniture.
func (b *Building) furnish(e *emitter, ri int, rng *rng) {
	r := b.Rooms[ri]
	p := &placer{r: r, rng: rng}
	for _, d := range b.Doors {
		if d.RoomA != ri && d.RoomB != ri {
			continue
		}
		depth := d.B - d.A + 0.15
		if d.Kind == DoorGarage {
			depth = 4.8 // a parked car
		}
		if q, ok := doorZone(r, d, depth); ok {
			p.blocked = append(p.blocked, q)
		}
	}
	if b.Floors > 2 && r.Type == RoomHall {
		return // the stair landings and central aisle must remain clear
	}
	if st := b.stair; st != nil && r.Type == RoomHall {
		// stair (and the landing at its foot / head)
		q := rect{st.x0, st.z0, st.x1, st.z1}
		if r.Storey == 0 {
			q.z1 = math.Min(r.Z1, st.z1+0.9)
		} else {
			q.z0 = math.Max(r.Z0, st.z0-0.9)
		}
		p.blocked = append(p.blocked, q)
	}
	for _, w := range b.Windows {
		if w.Room != ri {
			continue
		}
		for s := sideBack; s <= sideLeft; s++ {
			axis, f, _, _ := r.face(s)
			if axis == w.Axis && math.Abs(math.Abs(f-w.Line)-b.style.tExt/2) < 1e-6 {
				p.windows[s] = append(p.windows[s], w)
			}
		}
	}
	put := func(f furn, q rect, yaw float64) {
		c := Component{Kind: f.kind, Material: f.mat, Flags: FlagInterior, Room: ri, Storey: r.Storey,
			Pos: [3]float64{(q.x0 + q.x1) / 2, r.Floor + f.h/2, (q.z0 + q.z1) / 2},
			Yaw: yaw, Size: [3]float64{q.x1 - q.x0, f.h, q.z1 - q.z0}, Mass: f.mass, Class: structure.Payload}
		if math.Abs(math.Sin(yaw)) > 0.5 { // q is in building axes; Size is local (before yaw)
			c.Size = [3]float64{q.z1 - q.z0, f.h, q.x1 - q.x0}
		}
		e.add(c)
		p.placed = append(p.placed, q)
	}
	wall := func(f furn, clear float64, sides []side) bool {
		q, s, yaw, ok := p.wallSpot(item{f.w, f.d, f.h, clear}, sides)
		if !ok {
			return false
		}
		put(f, q, yaw)
		if clear > 0 {
			p.clear = append(p.clear, frontOf(q, s, clear, r))
		}
		return true
	}
	switch r.Type {
	case RoomBedroom, RoomMaster:
		bed := fSingleBed
		if r.Type == RoomMaster {
			bed = fKingBed
		} else if math.Min(r.X1-r.X0, r.Z1-r.Z0) >= 3.0 && rng.Chance(0.6) {
			bed = fDoubleBed
		}
		b.placeBed(p, bed, put)
		wall(fWardrobe, 0.8, nil)
		if r.Type == RoomMaster || rng.Chance(0.5) {
			wall(fDresser, 0.7, nil)
		}
		if r.Type == RoomBedroom && rng.Chance(0.6) {
			b.placeDesk(p, put)
		}
	case RoomLiving, RoomFamily:
		b.placeSofaSet(p, put)
		wall(fTVUnit, 0.6, nil)
		wall(fArmchair, 0.5, nil)
		wall(fBookshelf, 0.6, nil)
		if r.Type == RoomFamily && rng.Chance(0.5) {
			b.placeTable(p, fDining4, put)
		}
	case RoomKitchen:
		sides := []side{sideBack, sideRight, sideFront, sideLeft}
		wall(fFridge, 0.9, sides)
		wall(fSink, 0.9, sides)
		wall(fStove, 0.9, sides)
		for range 4 {
			wall(fCounter, 0.9, sides)
		}
		if r.Area() > 9 {
			b.placeTable(p, fDining4, put)
		}
	case RoomDining:
		if !b.placeTable(p, fDining6, put) {
			b.placeTable(p, fDining4, put)
		}
		wall(fSideboard, 0.6, nil)
	case RoomBathroom:
		if !wall(fBathtub, 0.6, nil) {
			wall(fShower, 0.6, nil)
		}
		wall(fToilet, 0.6, nil)
		wall(fBasin, 0.6, nil)
	case RoomWC:
		wall(fToilet, 0.55, nil)
		wall(fSmallBasin, 0.5, nil)
	case RoomUtility:
		wall(fWasher, 0.8, nil)
		wall(fDryer, 0.8, nil)
		wall(fCounter, 0.8, nil)
	case RoomStudy:
		b.placeDesk(p, put)
		wall(fBookshelf, 0.6, nil)
		wall(fArmchair, 0.5, nil)
	case RoomHall:
		wall(fShoeCab, 0.6, nil)
	case RoomGarage:
		wall(fWorkbench, 0.5, []side{sideBack, sideLeft, sideRight})
		wall(fShelving, 0.6, []side{sideLeft, sideRight, sideBack})
	}
}

// doorZone returns the swing/circulation rectangle in room r in front of door d.
func doorZone(r Room, d Door, depth float64) (rect, bool) {
	a, b := d.A-0.05, d.B+0.05
	for s := sideBack; s <= sideLeft; s++ {
		axis, f, _, _ := r.face(s)
		if axis != d.Axis || math.Abs(f-d.Line) > 0.5 {
			continue
		}
		var q rect
		switch s {
		case sideBack:
			q = rect{a, r.Z0, b, r.Z0 + depth}
		case sideFront:
			q = rect{a, r.Z1 - depth, b, r.Z1}
		case sideLeft:
			q = rect{r.X0, a, r.X0 + depth, b}
		default:
			q = rect{r.X1 - depth, a, r.X1, b}
		}
		return clip(q, r), true
	}
	return rect{}, false
}

func frontOf(q rect, s side, c float64, r Room) rect {
	switch s {
	case sideBack:
		return clip(rect{q.x0, q.z1, q.x1, q.z1 + c}, r)
	case sideFront:
		return clip(rect{q.x0, q.z0 - c, q.x1, q.z0}, r)
	case sideLeft:
		return clip(rect{q.x1, q.z0, q.x1 + c, q.z1}, r)
	default:
		return clip(rect{q.x0 - c, q.z0, q.x0, q.z1}, r)
	}
}

// along returns the sub-rectangle of a wall-placed footprint q (side s)
// from offset o to o+w along the wall (offset measured in the same
// direction as wallRect's u).
func along(q rect, s side, o, w float64) rect {
	switch s {
	case sideBack:
		return rect{q.x0 + o, q.z0, q.x0 + o + w, q.z1}
	case sideFront:
		return rect{q.x1 - o - w, q.z0, q.x1 - o, q.z1}
	case sideLeft:
		return rect{q.x0, q.z1 - o - w, q.x1, q.z1 - o}
	default:
		return rect{q.x0, q.z0 + o, q.x1, q.z0 + o + w}
	}
}

// depthPart returns the part of a wall footprint from depth d0 to d1 away from the wall.
func depthPart(q rect, s side, d0, d1 float64) rect {
	switch s {
	case sideBack:
		return rect{q.x0, q.z0 + d0, q.x1, q.z0 + d1}
	case sideFront:
		return rect{q.x0, q.z1 - d1, q.x1, q.z1 - d0}
	case sideLeft:
		return rect{q.x0 + d0, q.z0, q.x0 + d1, q.z1}
	default:
		return rect{q.x1 - d1, q.z0, q.x1 - d0, q.z1}
	}
}

// placeBed puts a bed with its head against a wall and a nightstand on each
// side; in tight rooms it settles for one or no nightstand, then for the
// next smaller bed.
func (b *Building) placeBed(p *placer, bed furn, put func(furn, rect, float64)) {
	ns := fNightstand
	beds := []furn{bed}
	if bed == fKingBed {
		beds = append(beds, fDoubleBed)
	}
	if bed != fSingleBed {
		beds = append(beds, fSingleBed)
	}
	for _, bd := range beds {
		for stands := 2; stands >= 0; stands-- {
			w := bd.w + float64(stands)*(ns.w+0.05)
			q, s, yaw, ok := p.wallSpot(item{w, bd.d, bd.h, 0.6}, nil)
			if !ok {
				continue
			}
			o := 0.0
			if stands == 2 {
				put(ns, depthPart(along(q, s, 0, ns.w), s, 0, ns.d), yaw)
				o = ns.w + 0.05
			}
			put(bd, along(q, s, o, bd.w), yaw)
			if stands >= 1 {
				put(ns, depthPart(along(q, s, o+bd.w+0.05, ns.w), s, 0, ns.d), yaw)
			}
			p.clear = append(p.clear, frontOf(q, s, 0.6, p.r))
			return
		}
	}
}

// placeSofaSet puts a sofa against a wall with a coffee table in front.
func (b *Building) placeSofaSet(p *placer, put func(furn, rect, float64)) {
	d := fSofa.d + 0.45 + fCoffee.d
	q, s, yaw, ok := p.wallSpot(item{fSofa.w, d, fSofa.h, 0.5}, nil)
	if !ok {
		if q, s, yaw, ok = p.wallSpot(item{fSofa.w, fSofa.d, fSofa.h, 0.8}, nil); ok {
			put(fSofa, q, yaw)
			p.clear = append(p.clear, frontOf(q, s, 0.8, p.r))
		}
		return
	}
	put(fSofa, depthPart(q, s, 0, fSofa.d), yaw)
	ct := depthPart(along(q, s, (fSofa.w-fCoffee.w)/2, fCoffee.w), s, fSofa.d+0.45, d)
	put(fCoffee, ct, yaw)
	p.clear = append(p.clear, depthPart(q, s, fSofa.d, fSofa.d+0.45), frontOf(q, s, 0.5, p.r))
}

// placeDesk puts a desk against a wall with its chair in front.
func (b *Building) placeDesk(p *placer, put func(furn, rect, float64)) {
	d := fDesk.d + 0.1 + fChair.d
	q, s, yaw, ok := p.wallSpot(item{fDesk.w, d, fDesk.h, 0.4}, nil)
	if !ok {
		return
	}
	put(fDesk, depthPart(q, s, 0, fDesk.d), yaw)
	put(fChair, depthPart(along(q, s, (fDesk.w-fChair.w)/2, fChair.w), s, fDesk.d+0.1, d), yaw+math.Pi)
	p.clear = append(p.clear, frontOf(q, s, 0.4, p.r))
}

// placeTable puts a free-standing table with chairs around it, as central
// as the room allows, leaving 0.6 m circulation around the chairs.
func (b *Building) placeTable(p *placer, t furn, put func(furn, rect, float64)) bool {
	r := p.r
	const cg = 0.1 // chair gap
	cd := fChair.d
	W := t.w + 2*(cg+cd)
	D := t.d + 2*(cg+cd)
	type cand struct {
		q    rect
		dist float64
	}
	var cands []cand
	cx, cz := (r.X0+r.X1)/2, (r.Z0+r.Z1)/2
	for x := r.X0 + 0.3; x+W <= r.X1-0.3+1e-9; x += 0.1 {
		for z := r.Z0 + 0.3; z+D <= r.Z1-0.3+1e-9; z += 0.1 {
			q := rect{x, z, x + W, z + D}
			cands = append(cands, cand{q, math.Hypot(x+W/2-cx, z+D/2-cz)})
		}
	}
	slices.SortStableFunc(cands, func(a, b cand) int {
		switch {
		case a.dist < b.dist:
			return -1
		case a.dist > b.dist:
			return 1
		}
		return 0
	})
	for _, c := range cands {
		ring := rect{c.q.x0 - 0.3, c.q.z0 - 0.3, c.q.x1 + 0.3, c.q.z1 + 0.3}
		if !p.free(c.q, true) || !p.noFurniture(clip(ring, r)) {
			continue
		}
		q := c.q
		tq := rect{q.x0 + cg + cd, q.z0 + cg + cd, q.x1 - cg - cd, q.z1 - cg - cd}
		put(t, tq, 0)
		n := 2
		if t.w >= 1.5 {
			n = 3
		}
		for i := range n {
			x := tq.x0 + t.w*(float64(i)+0.5)/float64(n) - fChair.w/2
			put(fChair, rect{x, q.z0, x + fChair.w, q.z0 + cd}, 0)
			put(fChair, rect{x, q.z1 - cd, x + fChair.w, q.z1}, math.Pi)
		}
		p.clear = append(p.clear, clip(ring, r))
		return true
	}
	return false
}
