package settle

import (
	"math"
	"slices"
)

// side of a room: 0 -Z (back), 1 +X, 2 +Z (front), 3 -X.
type side int

const (
	sideBack side = iota
	sideRight
	sideFront
	sideLeft
)

// face returns the wall axis, the face coordinate and the along-wall range
// of room side s.
func (r Room) face(s side) (axis int, face, a, b float64) {
	switch s {
	case sideBack:
		return 0, r.Z0, r.X0, r.X1
	case sideFront:
		return 0, r.Z1, r.X0, r.X1
	case sideRight:
		return 1, r.X1, r.Z0, r.Z1
	default:
		return 1, r.X0, r.Z0, r.Z1
	}
}

// outward returns the outward normal of side s as (dx, dz).
func (s side) outward() (dx, dz float64) {
	n := [4][2]float64{{0, -1}, {1, 0}, {0, 1}, {-1, 0}}[s]
	return n[0], n[1]
}

// wallAt finds the wall line of storey k on the given axis whose low face
// (low=true, i.e. the wall lies on the + side of face) or high face equals
// face, covering [a, b].
func (h *house) wallAt(k, axis int, face float64, low bool, a, b float64) int {
	for i, w := range h.walls {
		if w.storey != k || w.axis != axis {
			continue
		}
		f := w.c1
		if low {
			f = w.c0
		}
		if math.Abs(f-face) > 1e-6 {
			continue
		}
		if w.a <= a+1e-6 && b <= w.b+1e-6 {
			return i
		}
	}
	return -1
}

// sideWall returns the wall on side s of room r covering [a, b].
func (h *house) sideWall(r Room, s side, a, b float64) int {
	axis, f, _, _ := r.face(s)
	return h.wallAt(r.Storey, axis, f, s == sideFront || s == sideRight, a, b)
}

// addDoor registers a door on side s of room ri, spanning [a, b] along the
// wall, to room other (-1 = outside). It returns false if no wall carries it.
func (h *house) addDoor(ri int, s side, a, b float64, other int, kind DoorKind, head float64) bool {
	r := h.b.Rooms[ri]
	wi := h.sideWall(r, s, a, b)
	if wi < 0 {
		return false
	}
	w := &h.walls[wi]
	if a-w.a < 0.3-1e-9 || w.b-b < 0.3-1e-9 {
		return false
	}
	for _, o := range w.open { // keep ≥ 0.45 m piers between openings
		if a < o.b+0.45 && b > o.a-0.45 {
			return false
		}
	}
	if other < 0 { // an outside door must open to the outside over its whole width
		for _, u := range []float64{a + 0.02, (a + b) / 2, b - 0.02} {
			if !h.exteriorAt(r, s, u) {
				return false
			}
		}
	}
	// Neither side may open onto the stair (or the stairwell above it).
	if st := h.b.stair; st != nil {
		const reach = 1.0 // swing + step-through depth beyond the wall faces
		var x0, z0, x1, z1 float64
		if w.axis == 0 {
			x0, x1, z0, z1 = a, b, w.c0-reach, w.c1+reach
		} else {
			x0, x1, z0, z1 = w.c0-reach, w.c1+reach, a, b
		}
		if z0 < st.z1 && st.z0 < z1 && (h.b.Floors > 2 || x0 < st.x1 && st.x0 < x1) {
			return false
		}
	}
	d := len(h.b.Doors)
	h.b.Doors = append(h.b.Doors, Door{Kind: kind, Storey: r.Storey, Axis: w.axis, Line: w.mid(), A: a, B: b, Head: head, RoomA: ri, RoomB: other})
	w.open = append(w.open, opening{a: a, b: b, v0: 0, v1: head, door: d, window: -1})
	return true
}

// exteriorSpan reports whether the wall on side s of room r is an outside
// wall at position u (along the wall) with nothing built outside it at this
// or any lower storey (so windows never look onto a lower roof).
func (h *house) exteriorAt(r Room, s side, u float64) bool {
	dx, dz := s.outward()
	t := h.st.tExt + 0.05
	_, f, _, _ := r.face(s)
	var x, z float64
	if s == sideBack || s == sideFront {
		x, z = u, f+dz*t
	} else {
		x, z = f+dx*t, u
	}
	for k := 0; k <= r.Storey; k++ {
		if h.b.storeyOwner(k, x, z) >= 0 {
			return false
		}
	}
	return true
}

// exteriorIntervals returns the sub-intervals of room side s that are
// outside walls (sampled every 0.1 m).
func (h *house) exteriorIntervals(r Room, s side) [][2]float64 {
	_, _, a, b := r.face(s)
	var out [][2]float64
	start := math.NaN()
	const step = 0.1
	n := int(math.Floor((b - a) / step))
	for i := 0; i <= n; i++ {
		u := math.Min(a+float64(i)*step, b)
		ext := h.exteriorAt(r, s, u)
		switch {
		case ext && math.IsNaN(start):
			start = u
		case !ext && !math.IsNaN(start):
			out = append(out, [2]float64{start, u - step})
			start = math.NaN()
		}
	}
	if !math.IsNaN(start) {
		out = append(out, [2]float64{start, b})
	}
	return out
}

// connect places doors: rooms open onto the hall, the hall gets the front
// (and possibly a back) door, wings and the garage connect through the
// party wall to the best adjoining room, the garage gets its vehicle door.
func (h *house) connect() {
	if h.compact {
		h.bungalowDoors()
	} else {
		h.hallDoors()
	}
	h.wingDoors()
}

func (h *house) hallDoors() {
	b := h.b
	st := b.stair
	for k, hi := range h.hall {
		for ri, r := range b.Rooms {
			if r.Storey != k || r.Mass != 0 || r.Type == RoomHall {
				continue
			}
			var s side
			switch {
			case h.touchesX(r.X1, hi, k, true):
				s = sideRight
			case h.touchesX(r.X0, hi, k, false):
				s = sideLeft
			default:
				continue
			}
			w := 0.85
			if r.Type == RoomBathroom || r.Type == RoomWC {
				w = 0.75
			}
			lo, hiZ := r.Z0+0.3, r.Z1-0.3
			blocked := [2]float64{math.Inf(1), math.Inf(-1)}
			if st != nil {
				stairOnThisWall := (s == sideRight && st.x0 <= r.X1+wallTOf(h, k)+1e-6) || (s == sideLeft && st.x1 >= r.X0-wallTOf(h, k)-1e-6)
				if b.Floors > 2 || stairOnThisWall {
					blocked = [2]float64{st.z0 - 0.1, st.z1 + 0.1}
				}
			}
			cands := [][2]float64{{lo, math.Min(hiZ, blocked[0])}, {math.Max(lo, blocked[1]), hiZ}}
			if blocked[0] > blocked[1] {
				cands = [][2]float64{{lo, hiZ}}
			}
			best := [2]float64{}
			for _, c := range cands {
				if c[1]-c[0] > best[1]-best[0] {
					best = c
				}
			}
			if best[1]-best[0] < w {
				continue
			}
			// Prefer the front end of the room (near circulation), with variation.
			a := snap(best[1] - w - h.rng.Range(0, 0.4)*(best[1]-best[0]-w))
			a = clamp(a, best[0], best[1]-w)
			h.addDoor(ri, s, a, a+w, hi.room, DoorInterior, 2.05)
		}
	}
	// A kitchen sharing a partition with the living room gets a direct
	// serving route. Preserve independent access from the sleeping rooms.
	livingEntry := false
	if h.connected {
		for ri, r := range b.Rooms {
			if r.Type != RoomLiving || r.Storey != 0 {
				continue
			}
			for j, q := range b.Rooms {
				if q.Type != RoomKitchen || q.Storey != 0 || math.Abs(r.Z0-q.Z1-partT) > 1e-6 {
					continue
				}
				x0, x1 := math.Max(r.X0, q.X0), math.Min(r.X1, q.X1)
				if x1-x0 < 1.85 {
					continue
				}
				a := snap((x0 + x1 - 0.9) * 0.5)
				h.addDoor(ri, sideBack, a, a+0.9, j, DoorInterior, 2.05)
			}
			if st == nil && h.rng.Chance(0.62) {
				// Offset the door toward the passage, leaving a usable window bay.
				x := r.X0 + 0.5
				if r.X1 <= h.hall[0].x0 {
					x = r.X1 - 1.45
				}
				livingEntry = h.addDoor(ri, sideFront, x, x+0.95, -1, DoorFront, 2.1)
			}
			break
		}
	}
	// Front door into the hall (or into any room facing the street).
	hall := b.Rooms[h.hall[0].room]
	hw := hall.X1 - hall.X0
	fw := math.Min(1.0, hw-0.3)
	a := snap(hall.X0 + (hw-fw)/2)
	if !livingEntry && !h.addDoor(h.hall[0].room, sideFront, a, a+fw, -1, DoorFront, 2.1) && !h.placeOnExterior(h.hall[0].room, sideFront, fw, DoorFront, 2.1) {
		for ri, r := range b.Rooms {
			if r.Storey != 0 || r.Type == RoomGarage || r.Type == RoomHall {
				continue
			}
			if h.placeOnExterior(ri, sideFront, 0.95, DoorFront, 2.1) {
				break
			}
		}
	}
	// Back door: from the hall if its back wall is outside, else from the kitchen.
	if h.rng.Chance(0.7) {
		if !h.placeOnExterior(h.hall[0].room, sideBack, 0.9, DoorBack, 2.1) {
			for ri, r := range b.Rooms {
				if r.Storey == 0 && r.Type == RoomKitchen && h.placeOnExterior(ri, sideBack, 0.9, DoorBack, 2.1) {
					break
				}
			}
		}
	}
}

func (h *house) wingDoors() {
	b := h.b
	for ri, r := range b.Rooms {
		if r.Mass == 0 {
			continue
		}
		m := b.Masses[r.Mass]
		if r.Type == RoomGarage {
			gw := 2.5
			if m.X1-m.X0 > 5 {
				gw = 4.9
			}
			x := snap((r.X0+r.X1)/2 - gw/2)
			h.addDoor(ri, sideFront, x, x+gw, -1, DoorGarage, 2.15)
			b.Driveway = [2]float64{x + gw/2, m.Z1}
		}
		if !h.connectToMain(ri) {
			h.placeOnExterior(ri, sideBack, 0.9, DoorSide, 2.1)
			h.placeOnExterior(ri, sideLeft, 0.9, DoorSide, 2.1)
			h.placeOnExterior(ri, sideRight, 0.9, DoorSide, 2.1)
		}
	}
	if b.Flags&BuildingHasGarage == 0 {
		main := b.Masses[0]
		b.Driveway = [2]float64{main.X1 - 1.6, main.Z1 + 0.6}
	}
}

func wallTOf(h *house, k int) float64 {
	if len(h.b.Masses) > 0 && (h.b.Floors > 2 || h.b.Masses[0].Floors > 1 && k == 0) {
		return h.st.tBearing
	}
	return partT
}

// touchesX reports whether a room edge at x touches one of the hall walls
// (from the low side if low, else from the high side).
func (h *house) touchesX(x float64, hi hallInfo, k int, low bool) bool {
	t := wallTOf(h, k)
	for _, wx := range hi.wallX {
		if low && math.Abs(x-(wx-t/2)) < 1e-6 {
			return true
		}
		if !low && math.Abs(x-(wx+t/2)) < 1e-6 {
			return true
		}
	}
	return false
}

// placeOnExterior puts a door of width w on an outside part of side s of room ri.
func (h *house) placeOnExterior(ri int, s side, w float64, kind DoorKind, head float64) bool {
	r := h.b.Rooms[ri]
	if r.Storey > 0 {
		return false // no doors into thin air
	}
	for _, iv := range h.exteriorIntervals(r, s) {
		lo, hi := iv[0]+0.35, iv[1]-0.35
		if hi-lo < w {
			continue
		}
		// A rear service door at one end can share a short exterior
		// wall with the kitchen window, unlike a centred opening.
		if h.connected && r.Type == RoomKitchen && kind == DoorBack && hi-lo >= w+1.15 {
			a := snap(lo + 0.12)
			if h.addDoor(ri, s, a, a+w, -1, kind, head) {
				return true
			}
		}
		a := snap((lo + hi - w) / 2)
		if h.addDoor(ri, s, a, a+w, -1, kind, head) {
			return true
		}
	}
	return false
}

// connectToMain adds a door through the party wall between a wing/garage
// room and the best adjoining main-block room on the same storey.
func (h *house) connectToMain(ri int) bool {
	b := h.b
	r := b.Rooms[ri]
	prio := map[RoomType]int{RoomHall: 0, RoomUtility: 1, RoomKitchen: 2, RoomFamily: 3, RoomDining: 3, RoomLiving: 4, RoomStudy: 5}
	if r.Type != RoomGarage {
		prio = map[RoomType]int{RoomHall: 0, RoomLiving: 1, RoomKitchen: 2, RoomDining: 2, RoomFamily: 3}
		if r.Storey > 0 {
			prio[RoomBedroom], prio[RoomMaster] = 6, 6
		}
	}
	type cand struct {
		room   int
		s      side
		lo, hi float64
		p      int
	}
	var cands []cand
	for oi, o := range b.Rooms {
		if o.Storey != r.Storey || o.Mass != 0 {
			continue
		}
		p, ok := prio[o.Type]
		if !ok {
			// never through a garage into a bedroom or bathroom; ground-floor
			// wings use an outside door instead
			if r.Type == RoomGarage || r.Storey == 0 {
				continue
			}
			p = 9
		}
		for _, s := range []side{sideBack, sideRight, sideFront, sideLeft} {
			axis, f, a, bb := r.face(s)
			oAxis, of, oa, ob := o.face((s + 2) % 4)
			if axis != oAxis || math.Abs(math.Abs(f-of)-h.st.tExt) > 1e-6 {
				continue
			}
			lo, hi := math.Max(a, oa)+0.15, math.Min(bb, ob)-0.15
			if hi-lo < 0.9 {
				continue
			}
			cands = append(cands, cand{oi, s, lo, hi, p})
		}
	}
	slices.SortStableFunc(cands, func(x, y cand) int { return x.p - y.p })
	const w = 0.9
	for _, c := range cands {
		for _, a := range []float64{snap((c.lo + c.hi - w) / 2), snap(c.lo + 0.05), snap(c.hi - w - 0.05)} {
			if a >= c.lo-1e-9 && a+w <= c.hi+1e-9 && h.addDoor(ri, c.s, a, a+w, c.room, DoorInterior, 2.05) {
				return true
			}
		}
	}
	return false
}

// windowSpec returns width range, sill and head heights for a room type.
func windowSpec(t RoomType) (wmin, wmax, sill, head float64) {
	switch t {
	case RoomLiving, RoomFamily:
		return 1.6, 2.2, 0.75, 2.2
	case RoomKitchen:
		return 1.0, 1.4, 1.05, 2.2
	case RoomBathroom, RoomWC:
		return 0.6, 0.7, 1.45, 2.05
	case RoomUtility:
		return 0.7, 0.9, 1.25, 2.1
	case RoomGarage:
		return 0.8, 1.0, 1.4, 2.05
	case RoomHall:
		return 0.8, 1.0, 1.0, 2.2
	default:
		return 1.2, 1.6, 0.9, 2.2
	}
}

// fenestrate places windows on the outside walls of every room, evenly
// spaced, keeping clear of corners, doors and other openings.
func (h *house) fenestrate() {
	b := h.b
	for ri, r := range b.Rooms {
		if r.Type == RoomHall && r.Storey == 0 {
			continue
		}
		wmin, wmax, sill, head := windowSpec(r.Type)
		for s := sideBack; s <= sideLeft; s++ {
			if r.Type == RoomGarage && s == sideFront {
				continue
			}
			for _, iv := range h.exteriorIntervals(r, s) {
				lo, hi := iv[0]+0.5, iv[1]-0.5
				L := hi - lo
				if L < wmin {
					continue
				}
				n := 1
				if r.Type != RoomBathroom && r.Type != RoomWC && r.Type != RoomHall {
					n = int(clamp(math.Floor(L/3.2)+1, 1, 3))
				}
				ww := math.Min(h.rng.Range(wmin, wmax), L/float64(n)-0.6)
				if ww < wmin*0.8 {
					n, ww = 1, math.Min(wmax, L)
				}
				if ww < 0.5 {
					continue
				}
				for i := range n {
					c := lo + L*(float64(i)+0.5)/float64(n)
					a := snap(c - ww/2)
					h.addWindow(ri, s, a, a+ww, sill, head)
				}
			}
		}
	}
}

func (h *house) addWindow(ri int, s side, a, b, sill, head float64) bool {
	r := h.b.Rooms[ri]
	wi := h.sideWall(r, s, a, b)
	if wi < 0 {
		return false
	}
	w := &h.walls[wi]
	if a-w.a < 0.45 || w.b-b < 0.45 {
		return false
	}
	for _, o := range w.open {
		if a < o.b+0.45 && b > o.a-0.45 {
			return false
		}
	}
	idx := len(h.b.Windows)
	h.b.Windows = append(h.b.Windows, Window{Storey: r.Storey, Room: ri, Axis: w.axis, Line: w.mid(), A: a, B: b, Sill: sill, Head: head})
	w.open = append(w.open, opening{a: a, b: b, v0: sill, v1: head, door: -1, window: idx})
	return true
}

// daylight fits a smaller off-centre light when a service door, party
// wall or short return ruled out the normal centered window. Never punch
// through the adjoining wing or relax the 450 mm masonry pier requirement.
func (h *house) daylight() {
	lit := make([]bool, len(h.b.Rooms))
	for _, win := range h.b.Windows {
		lit[win.Room] = true
	}
	for i, r := range h.b.Rooms {
		if lit[i] {
			continue
		}
		switch r.Type {
		case RoomKitchen, RoomBedroom, RoomMaster, RoomLiving, RoomHall:
		default:
			continue
		}
		_, _, sill, head := windowSpec(r.Type)
		h.fitLight(i, r, sill, head)
	}
}

func (h *house) fitLight(i int, r Room, sill, head float64) {
	for _, width := range []float64{1.05, 0.8, 0.6} {
		for s := sideBack; s <= sideLeft; s++ {
			if r.Type == RoomHall && s != sideFront {
				continue
			}
			for _, iv := range h.exteriorIntervals(r, s) {
				lo, hi := iv[0]+0.1, iv[1]-width-0.1
				for step := 0; step <= int(math.Ceil((hi-lo)*20)); step++ {
					delta := float64((step+1)/2) * 0.05
					if step%2 == 1 {
						delta = -delta
					}
					a := snap((lo+hi)*0.5 + delta)
					if a >= lo && a <= hi && h.addWindow(i, s, a, a+width, sill, head) {
						return
					}
				}
			}
		}
	}
}
