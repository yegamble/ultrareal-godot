package settlement

import (
	"context"
	"math"
	"slices"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/stream"
	"ultrareal/core/structure"
	"ultrareal/core/world"
)

// meshMaxLOD is the coarsest LOD whose chunks carry road furniture meshes
// (kerbs, markings, driveway slabs are invisible beyond ~128 m).
const meshMaxLOD = 1

// FillChunk implements sim.ChunkFiller. Sections:
//   - BUILDINGS (chunks with buildings): every building whose origin lies in
//     the chunk, exterior head always, interior tail only at detail 1
//     (indices are identical at both levels); current state and health;
//     detached components that settled carry their resting pose;
//   - DEBRIS (when any sent component has a settled pose);
//   - MOVING (when any sent component is in flight: last reported pose and
//     velocity; its BUILDINGS record carries that pose like DEBRIS does);
//   - MESH (LOD <= 1, chunks with road furniture);
//   - POINTS (chunks with street furniture);
//   - PROPS (always at detail 1, so props that left a chunk are cleared):
//     generated props still at their origin, then props owned by the chunk
//     through a delta (moved here, moved within, player-placed), by id.
func (l *Layer) FillChunk(ctx context.Context, key stream.Key, cd *proto.ChunkData) error {
	c := key.Coord
	l.mu.RLock()
	defer l.mu.RUnlock()
	if l.plan != nil {
		l.fillBuildings(c, key.Detail, cd)
		if key.LOD <= meshMaxLOD {
			cd.Meshes = append(cd.Meshes, l.roadMeshes(c)...)
		}
		if fs := l.plan.PointFeaturesIn(c); len(fs) > 0 {
			ox, oz := c.Origin()
			pts := make([]proto.Point, len(fs))
			for i, f := range fs {
				pts[i] = proto.Point{Kind: uint16(f.Kind), Pos: [3]float32{float32(f.Pos[0] - ox), float32(f.Pos[1]), float32(f.Pos[2] - oz)}, Yaw: float32(f.Yaw)}
			}
			cd.Points = &proto.Points{Points: pts}
		}
	}
	if key.Detail {
		l.fillProps(c, cd)
	}
	return ctx.Err()
}

func (l *Layer) fillBuildings(c world.ChunkCoord, detail bool, cd *proto.ChunkData) {
	bs := l.plan.BuildingsIn(c)
	if len(bs) == 0 {
		return
	}
	out := make([]proto.Building, len(bs))
	var pieces []proto.DebrisPiece
	var flying []proto.MovingPiece
	for i, b := range bs {
		wc := l.wire(l.bldIdx[b.ID])
		comps, links := wc.head, wc.headLinks
		if detail {
			comps, links = wc.all, wc.allLinks
		}
		if st := l.blds[b.ID]; st != nil {
			comps = slices.Clone(comps)
			for k := range comps {
				if s := st.st.Status[k]; s != structure.Intact || st.st.Damage[k] != 0 {
					comps[k].State = uint8(s)
					comps[k].Health = float32(1 - st.st.Damage[k])
				}
			}
			for k := range st.open {
				if int(k) < len(comps) {
					comps[k].Flags |= proto.CompOpen
				}
			}
			first := len(pieces)
			for k, p := range st.debris {
				if int(k) >= len(comps) {
					continue // interior debris is not sent at detail 0
				}
				comps[k].Pos, comps[k].Yaw = toLocal(b, p)
				pieces = append(pieces, proto.DebrisPiece{Building: uint64(b.ID), Component: k, Pos: p.Pos, Rot: p.Rot})
			}
			added := pieces[first:]
			slices.SortFunc(added, func(a, b proto.DebrisPiece) int { return int(a.Component) - int(b.Component) })
			firstMoving := len(flying)
			for k, m := range st.moving {
				if int(k) >= len(comps) {
					continue // interior debris is not sent at detail 0
				}
				comps[k].Pos, comps[k].Yaw = toLocal(b, m.pose)
				flying = append(flying, proto.MovingPiece{Building: uint64(b.ID), Component: k, Pos: m.Pos, Rot: m.Rot,
					LinVel: m.lin, AngVel: m.ang, Flags: m.flags})
			}
			slices.SortFunc(flying[firstMoving:], func(a, b proto.MovingPiece) int { return int(a.Component) - int(b.Component) })
		}
		out[i] = proto.Building{ID: uint64(b.ID), Origin: b.Origin, Yaw: float32(b.Yaw), Style: b.Style,
			Floors: b.Floors, Flags: b.Flags, Components: comps, Links: links}
	}
	cd.Buildings = &proto.Buildings{Buildings: out}
	if len(pieces) > 0 {
		cd.Debris = &proto.Debris{Pieces: pieces}
	}
	if len(flying) > 0 {
		cd.Moving = &proto.Moving{Pieces: flying}
	}
}

// toLocal converts a world pose into the building-local position and yaw
// of the BUILDINGS record (rotation about Y only; DEBRIS has the exact pose).
func toLocal(b *settle.Building, p pose) ([3]float32, float32) {
	dx, dy, dz := p.Pos[0]-b.Origin[0], p.Pos[1]-b.Origin[1], p.Pos[2]-b.Origin[2]
	s, co := math.Sincos(b.Yaw)
	lx, lz := dx*co-dz*s, dx*s+dz*co
	x, y, z, w := float64(p.Rot[0]), float64(p.Rot[1]), float64(p.Rot[2]), float64(p.Rot[3])
	yaw := math.Atan2(2*(w*y+x*z), 1-2*(y*y+x*x)) - b.Yaw
	return [3]float32{float32(lx), float32(dy), float32(lz)}, float32(math.Remainder(yaw, 2*math.Pi))
}

func (l *Layer) fillProps(c world.ChunkCoord, cd *proto.ChunkData) {
	var gen []settle.Prop
	if l.plan != nil {
		gen = l.plan.PropsIn(c)
	}
	own := l.props[c]
	ps := make([]proto.Prop, 0, len(gen)+len(own))
	for _, p := range gen {
		if _, gone := l.gone[p.ID]; gone {
			continue
		}
		ps = append(ps, proto.Prop{ID: uint64(p.ID), Kind: p.Kind, Pos: p.Pos,
			Rot: [4]float32{float32(p.Rot[0]), float32(p.Rot[1]), float32(p.Rot[2]), float32(p.Rot[3])}})
	}
	for _, p := range own {
		ps = append(ps, proto.Prop{ID: uint64(p.ID), Kind: p.Kind, Flags: p.Flags, Pos: p.Pos, Rot: p.Rot})
	}
	cd.Props = &proto.Props{Props: ps}
}

// roadMeshes returns the chunk's road furniture meshes (converted once and
// cached; shared read-only).
func (l *Layer) roadMeshes(c world.ChunkCoord) []proto.Mesh {
	if v, ok := l.meshes.Load(c); ok {
		return v.([]proto.Mesh)
	}
	ms := l.plan.RoadMeshesIn(c)
	out := make([]proto.Mesh, len(ms))
	for i, m := range ms {
		out[i] = proto.Mesh{Material: uint16(m.Material), Flags: m.Flags, Pos: m.Pos, Nrm: m.Nrm, Col: m.Col, Idx: m.Idx}
	}
	v, _ := l.meshes.LoadOrStore(c, out)
	return v.([]proto.Mesh)
}
