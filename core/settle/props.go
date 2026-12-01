package settle

import (
	"math"

	"ultrareal/core/material"
	"ultrareal/core/settle/internal/detrand"
	"ultrareal/core/world"
)

// PropShape is the collision primitive of a prop kind.
type PropShape string

const (
	ShapeBox      PropShape = "box"
	ShapeCylinder PropShape = "cylinder" // axis along Y, diameter = Size[0]
	ShapeSphere   PropShape = "sphere"   // diameter = Size[0]
)

// PropKind describes a kind of free physical object. The table is sent to
// Godot in WorldInfo.info_json.prop_kinds.
type PropKind struct {
	ID       uint16      `json:"id"`
	Name     string      `json:"name"`
	Shape    PropShape   `json:"shape"`
	Size     [3]float64  `json:"size"` // full extents, m (x, y, z)
	Mass     float64     `json:"mass"` // kg
	Material material.ID `json:"material"`
}

// Prop kind ids.
const (
	PropWheelieBin uint16 = iota
	PropCrate
	PropGardenChair
	PropGardenTable
	PropFootball
	PropPlantPot
	PropBarbecue
	PropBench
	PropPicnicTable
	PropTrafficCone
	PropBicycle
	PropWateringCan
	PropLitterBin
	PropWheelbarrow
	PropLawnMower
	PropKennel
)

// Typical dimensions and masses of common outdoor objects (manufacturer
// catalogue values: 240 L wheelie bin EN 840 580×1070×740 mm ≈ 12 kg empty,
// size-5 football 0.43 kg / 0.22 m, etc.). Plastic items use the rigid-PVC
// entry of the material table as the closest available polymer.
var propKinds = []PropKind{
	{PropWheelieBin, "wheelie_bin", ShapeBox, [3]float64{0.58, 1.07, 0.74}, 14, material.VinylSiding},
	{PropCrate, "wooden_crate", ShapeBox, [3]float64{0.6, 0.4, 0.4}, 6, material.Timber},
	{PropGardenChair, "garden_chair", ShapeBox, [3]float64{0.55, 0.85, 0.6}, 4, material.VinylSiding},
	{PropGardenTable, "garden_table", ShapeBox, [3]float64{0.9, 0.72, 0.9}, 12, material.VinylSiding},
	{PropFootball, "football", ShapeSphere, [3]float64{0.22, 0.22, 0.22}, 0.43, material.Fabric},
	{PropPlantPot, "plant_pot", ShapeCylinder, [3]float64{0.4, 0.38, 0.4}, 18, material.Ceramic},
	{PropBarbecue, "barbecue", ShapeBox, [3]float64{0.6, 1.0, 0.5}, 20, material.MetalSheet},
	{PropBench, "bench", ShapeBox, [3]float64{1.5, 0.8, 0.6}, 35, material.Timber},
	{PropPicnicTable, "picnic_table", ShapeBox, [3]float64{1.8, 0.75, 1.5}, 70, material.Timber},
	{PropTrafficCone, "traffic_cone", ShapeCylinder, [3]float64{0.36, 0.5, 0.36}, 2.5, material.VinylSiding},
	{PropBicycle, "bicycle", ShapeBox, [3]float64{1.75, 1.0, 0.6}, 14, material.Steel},
	{PropWateringCan, "watering_can", ShapeBox, [3]float64{0.45, 0.3, 0.18}, 1, material.MetalSheet},
	{PropLitterBin, "litter_bin", ShapeCylinder, [3]float64{0.5, 0.9, 0.5}, 25, material.MetalSheet},
	{PropWheelbarrow, "wheelbarrow", ShapeBox, [3]float64{1.4, 0.65, 0.6}, 15, material.Steel},
	{PropLawnMower, "lawn_mower", ShapeBox, [3]float64{0.55, 1.0, 1.4}, 30, material.MetalSheet},
	{PropKennel, "kennel", ShapeBox, [3]float64{0.8, 0.9, 1.0}, 20, material.Timber},
}

// PropKinds returns the prop kind table in id order (a copy).
func PropKinds() []PropKind { return append([]PropKind(nil), propKinds...) }

// Prop is a generated free object: original pose (world position of its
// centre, rotation quaternion x, y, z, w).
type Prop struct {
	ID   world.EntityID `json:"id"`
	Kind uint16         `json:"kind"`
	Pos  [3]float64     `json:"pos"`
	Rot  [4]float64     `json:"rot"`
	Lot  int            `json:"lot"`
}

func yawQuat(yaw float64) [4]float64 {
	s, c := math.Sincos(yaw / 2)
	return [4]float64{0, s, 0, c}
}

func propRadius(k uint16) float64 {
	s := propKinds[k].Size
	return math.Hypot(s[0], s[2]) / 2
}

// placeProps scatters loose objects: bins by the driveway, garden
// furniture and toys in back yards, pots by the front door, benches and
// picnic tables in parks.
func (pl *planner) placeProps() {
	for _, l := range pl.lots {
		if l.Building < 0 && l.Zone != ZonePark {
			continue
		}
		rng := detrand.New(detrand.Derive(pl.seed, domProp, int64(l.Index)))
		var placed []Prop
		try := func(kind uint16, q Vec2, yaw float64) bool {
			r := propRadius(kind)
			if !l.Box.Grow(-0.4).Contains(q, -r) {
				return false
			}
			if l.Building >= 0 && pl.buildings[l.Building].footprint().Dist(q) < r+0.4 {
				return false
			}
			if l.Driveway >= 0 && pl.drives[l.Driveway].box.Dist(q) < r+0.2 {
				return false
			}
			for _, o := range placed {
				if (Vec2{o.Pos[0], o.Pos[2]}).Dist(q) < r+propRadius(o.Kind)+0.15 {
					return false
				}
			}
			k := propKinds[kind]
			y := pl.groundY(q) + k.Size[1]/2
			id := world.EntityID(detrand.Derive(pl.seed, domPropID, int64(l.Index), int64(len(placed)))) &^ world.RuntimeIDBit
			placed = append(placed, Prop{ID: id, Kind: kind, Pos: [3]float64{q.X, y, q.Z}, Rot: yawQuat(yaw), Lot: l.Index})
			return true
		}
		// lot frame helpers: u along frontage from the centre, v depth from the front line
		at := func(u, v float64) Vec2 { return l.Front.Add(l.Box.U.Scale(u)).Add(l.Inward.Scale(v)) }
		yawIn := yawFacing(l.Inward)
		scatter := func(kind uint16, v0, v1 float64, n int) {
			for range n {
				for range 12 {
					q := at(rng.Range(-l.Box.HU, l.Box.HU), rng.Range(v0, v1))
					if try(kind, q, rng.Range(0, 2*math.Pi)) {
						break
					}
				}
			}
		}
		depth := 2 * l.Box.HV
		if l.Zone == ZonePark {
			for i := range 3 {
				u := (float64(i) - 1) * l.Box.HU * 0.6
				try(PropBench, at(u, depth*0.35), yawIn+math.Pi)
			}
			try(PropPicnicTable, at(rng.Range(-0.3, 0.3)*l.Box.HU, depth*0.65), rng.Range(0, math.Pi))
			try(PropLitterBin, at(l.Box.HU*0.8, 3), 0)
			scatter(PropFootball, 4, depth-2, 1)
			pl.props = append(pl.props, placed...)
			continue
		}
		b := pl.buildings[l.Building]
		d := pl.drives[l.Driveway]
		// Bins beside the driveway, near the house end.
		dir := d.b.Sub(d.a).Norm()
		side := dir.Perp()
		for i, k := range []uint16{PropWheelieBin, PropWheelieBin} {
			for _, sgn := range []float64{1, -1} {
				q := d.b.Sub(dir.Scale(1.5 + 0.8*float64(i))).Add(side.Scale(sgn * (d.halfW + 0.55)))
				if try(k, q, yawFacing(dir.Scale(-1))) {
					break
				}
			}
		}
		fp := b.footprint()
		frontV := fp.C.Sub(l.Front).Dot(l.Inward) - b.HalfD // depth of the facade from the front line
		backV := frontV + 2*b.HalfD
		// Pots by the front door.
		for _, d := range b.Doors {
			if d.Kind != DoorFront || d.Axis != 0 || !rng.Chance(0.6) {
				continue
			}
			o := Vec2{b.Origin[0], b.Origin[2]}
			z := d.Line + b.style.tExt/2 + 0.4
			try(PropPlantPot, o.Add(yawLocalToWorld(b.Yaw, d.A-0.4, z)), 0)
			try(PropPlantPot, o.Add(yawLocalToWorld(b.Yaw, d.B+0.4, z)), 0)
		}
		if backV < depth-4 {
			if rng.Chance(0.5) { // patio set
				c := at(rng.Range(-0.4, 0.4)*l.Box.HU, backV+2.5)
				if try(PropGardenTable, c, yawIn) {
					for k := range 4 {
						off := Vec2{1, 0}.Rotate(float64(k) * math.Pi / 2).Scale(0.85)
						try(PropGardenChair, c.Add(off), yawFacing(off.Scale(-1)))
					}
				}
			}
			if rng.Chance(0.35) {
				scatter(PropBarbecue, backV+1.5, backV+5, 1)
			}
			if rng.Chance(0.4) {
				scatter(PropFootball, backV+1, depth-1, 1)
			}
			for _, k := range []uint16{PropCrate, PropWheelbarrow, PropLawnMower, PropBicycle, PropKennel, PropWateringCan} {
				if rng.Chance(0.15) {
					scatter(k, backV+1, depth-1, 1)
				}
			}
		}
		if rng.Chance(0.1) {
			scatter(PropTrafficCone, 0.5, frontV-0.5, 1)
		}
		pl.props = append(pl.props, placed...)
	}
}
