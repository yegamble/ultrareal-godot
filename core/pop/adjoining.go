package pop

import (
	"math"

	"ultrareal/core/settle"
)

// The shortest route to the front door need not be part of the shortest
// route to the next room. Cache clear approaches to extra doorways once
// when furnishing the building. All coordinates here are building-local.
func (in *indoor) adjoining(b *settle.Building, furniture []settle.Component, par []transition) {
	for _, d := range b.Doors {
		a, z := d.RoomA, d.RoomB
		if a < 0 || z < 0 || par[a].parent == z || par[z].parent == a {
			continue
		}
		ra, rz := b.Rooms[a], b.Rooms[z]
		c, n := doorFrame(d, ra)
		for i, sp := range in.spots {
			var end vec3
			var next int
			switch int(sp.room) {
			case a:
				end, next = pointInRoom(c, n, -1, ra), z
			case z:
				end, next = pointInRoom(c, n, 1, rz), a
			default:
				continue
			}
			if r := approachDoor(b, furniture, sp, end); r != nil {
				if in.adjacent == nil {
					in.adjacent = make(map[[2]int16]*route)
				}
				in.adjacent[[2]int16{int16(i), int16(next)}] = r
			}
		}
	}
}

func approachDoor(b *settle.Building, furniture []settle.Component, sp spot, end vec3) *route {
	room := b.Rooms[sp.room]
	x, z := worldToLocal(b.Origin, b.Yaw, sp.pos[0], sp.pos[2])
	start := vec3{x, room.Floor, z}
	points := []vec3{sp.pos}
	world := func(p vec3) vec3 { return localToWorld(b.Origin, b.Yaw, p[0], p[1], p[2]) }
	const clearance = 0.22
	if sp.kind == spotSeat {
		// Stand in front of the cushion before turning into the aisle.
		normal := math.Round((sp.heading-b.Yaw)/(math.Pi/2)) * (math.Pi / 2)
		s, c := math.Sincos(normal)
		start = start.add(vec3{.45 * s, 0, .45 * c})
		points = append(points, world(start))
		for i := 0; i < 14 && !clearOfFurniture(start, int(sp.room), room.Floor, furniture, clearance); i++ {
			start = start.add(vec3{.025 * s, 0, .025 * c})
		}
		if start.distXZ(vec3{x, room.Floor, z}) > .451 {
			points = append(points, world(start))
		}
	} else if sp.kind != spotStand {
		return nil
	}
	if start[0] < room.X0+clearance || start[0] > room.X1-clearance || start[2] < room.Z0+clearance || start[2] > room.Z1-clearance {
		return nil
	}
	clear := func(a, c vec3) bool {
		steps := max(1, int(math.Ceil(a.distXZ(c)/.1)))
		for j := 0; j <= steps; j++ {
			if !clearOfFurniture(a.lerp(c, float64(j)/float64(steps)), int(sp.room), room.Floor, furniture, clearance) {
				return false
			}
		}
		return true
	}
	// Try the diagonal and the two aisles parallel to the walls.
	if !clear(start, end) {
		bend := vec3{start[0], room.Floor, end[2]}
		if !clear(start, bend) || !clear(bend, end) {
			bend = vec3{end[0], room.Floor, start[2]}
			if !clear(start, bend) || !clear(bend, end) {
				return nil
			}
		}
		points = append(points, world(bend))
	}
	points = append(points, world(end))
	rooms := make([]int16, len(points))
	for i := range rooms {
		rooms[i] = sp.room
	}
	r := newRoute(points, rooms)
	return &r
}

func clearOfFurniture(p vec3, ri int, floor float64, furniture []settle.Component, radius float64) bool {
	for i := range furniture {
		c := &furniture[i]
		if c.Room != ri || c.Pos[1]-c.Size[1]/2 > floor+1.9 {
			continue
		}
		x, z := worldToLocal(c.Pos, c.Yaw, p[0], p[2])
		if math.Abs(x) < c.Size[0]/2+radius && math.Abs(z) < c.Size[2]/2+radius {
			return false
		}
	}
	return true
}
