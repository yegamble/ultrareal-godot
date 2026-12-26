package pop

import (
	"ultrareal/core/settle"
)

// Look for two unobstructed standing positions beyond the waiting room.
// The patient is nearest the door. The original partitions and furnishings
// of the converted premises remain in place, including any sink/counter.
func consultRoom(b *settle.Building, furniture []settle.Component, entrance int, seen []bool, par []transition) (int, vec3, vec3, bool) {
	for ri, r := range b.Rooms {
		if !seen[ri] || ri == entrance || r.Storey != 0 {
			continue
		}
		switch r.Type {
		case settle.RoomStudy, settle.RoomFamily, settle.RoomDining, settle.RoomKitchen:
		default:
			continue
		}
		door := vec3(par[ri].inChild)
		clear := func(p vec3) bool {
			if p[0] < r.X0+0.36 || p[0] > r.X1-0.36 || p[2] < r.Z0+0.36 || p[2] > r.Z1-0.36 {
				return false
			}
			return clearOfFurniture(p, ri, r.Floor, furniture, 0.32)
		}
		centre := vec3{(r.X0 + r.X1) * 0.5, r.Floor, (r.Z0 + r.Z1) * 0.5}
		for _, dx := range []float64{0, -0.35, 0.35} {
			for _, dz := range []float64{0, -0.35, 0.35} {
				mid := centre.add(vec3{dx, 0, dz})
				toward := xz(mid).Sub(xz(door)).Norm()
				for _, axis := range []settle.Vec2{toward, toward.Perp()} {
					p, q := stepAlong(mid, axis, 0.60), stepAlong(mid, axis, -0.60)
					if p.distXZ(q) < 1.19 || q.distXZ(door) < 0.82 || !clear(p) || !clear(q) {
						continue
					}
					ok := true
					for _, a := range []vec3{p, q} {
						for d := 0.4; d < a.distXZ(door); d += 0.16 {
							if !clear(door.lerp(a, d/a.distXZ(door))) {
								ok = false
								break
							}
						}
					}
					if ok {
						return ri, p, q, true
					}
				}
			}
		}
	}
	return -1, vec3{}, vec3{}, false
}

// Expand the stay after transport reservations. Waiting and checkout are
// inside the existing slot, so the reserved parking and return walk remain
// valid for both driving and walking patients.
func (m *Model) planDay(pi int, day int64, pl *Plan) error {
	if err := m.travelDay(pi, day, pl); err != nil {
		return err
	}
	for k := 1; k < pl.n-1; k++ {
		s := pl.segs[k]
		if s.purpose != PurAppointment || s.walk || s.a.kind != anSpot || !pl.segs[k-1].walk || !pl.segs[k+1].walk {
			continue
		}
		in := m.rooms.get(int(s.a.bld))
		staff := m.venues[s.a.bld].staff
		if in.consult < 0 || len(staff) == 0 || m.census.people[staff[0]].destination.idx != int32(in.consult) || pl.n+4 > len(pl.segs) {
			continue
		}
		target := anchor{kind: anSpot, bld: s.a.bld, idx: int32(in.consult + 1)}
		walk := func(a, b anchor, speed float64) (seg, error) {
			l, err := m.legLength(a, b)
			return seg{walk: true, a: a, b: b, speed: speed, length: l, purpose: PurAppointment}, err
		}
		out, err := walk(s.a, target, pl.segs[k-1].speed)
		if err != nil {
			return err
		}
		back, err := walk(target, s.a, pl.segs[k+1].speed)
		if err != nil {
			return err
		}
		out.t0 = s.t0 + 180
		out.t1 = out.t0 + out.length/out.speed
		back.t1 = s.t1 - 60
		back.t0 = back.t1 - back.length/back.speed
		if back.t0 <= out.t1 {
			continue
		}
		copy(pl.segs[k+5:], pl.segs[k+1:pl.n])
		pl.segs[k].t1 = out.t0
		pl.segs[k+1] = out
		pl.segs[k+2] = seg{a: target, t0: out.t1, t1: back.t0, purpose: PurAppointment, act: ActTalking}
		pl.segs[k+3] = back
		pl.segs[k+4] = s
		pl.segs[k+4].t0 = back.t1
		pl.n += 4
		break
	}
	return nil
}
