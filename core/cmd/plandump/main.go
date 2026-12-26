// Command plandump renders a settlement plan top-down to a PNG for visual
// inspection: graded terrain with contours, surfaces (asphalt, sidewalks,
// yards), lots, buildings, street furniture and props; or, with -building,
// the floor plans of one house (walls, openings, rooms, stair, furniture).
//
//	go run ./cmd/plandump -seed 7 -out /tmp/plan.png
//	go run ./cmd/plandump -seed 7 -building 3 -out /tmp/house.png
package main

import (
	"flag"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"

	"ultrareal/core/settle"
	"ultrareal/core/world"
)

func main() {
	seed := flag.Uint64("seed", 1, "world seed")
	size := flag.Float64("size", 1000, "world size (m)")
	out := flag.String("out", "plan.png", "output PNG")
	ppm := flag.Float64("ppm", 1, "pixels per metre (overview)")
	cx := flag.Float64("cx", math.NaN(), "view centre x (default: whole world)")
	cz := flag.Float64("cz", math.NaN(), "view centre z")
	view := flag.Float64("view", 0, "view extent in metres (with -cx/-cz)")
	bi := flag.Int("building", -1, "render the floor plans of this building index")
	density := flag.Float64("density", 0.5, "building/urban/population/infrastructure density")
	arch := flag.String("arch", "", "Config.ArchStyle")
	hills := flag.Float64("hills", 1, "terrain relief multiplier")
	flag.Parse()

	cfg := world.Config{Seed: *seed, SizeM: *size, Preset: "suburb", BuildingDensity: *density, UrbanDensity: *density,
		PopulationDensity: *density, InfrastructureDensity: *density, ArchStyle: *arch, VegetationDensity: 0.6}
	base := Hills(*seed, *hills)
	plan := settle.NewPlan(cfg, base)
	s := plan.Summary()
	fmt.Fprintf(os.Stderr, "roads %d (%.0f m, %d cul-de-sacs) lots %d buildings %d (2-storey %d, garages %d) props %d features %v pop %d\n",
		s.Roads, s.RoadLengthM, s.CulDeSacs, s.Lots, s.Buildings, s.TwoStorey, s.Garages, s.Props, s.Features, s.Population)
	var img *image.RGBA
	if *bi >= 0 {
		bs := plan.Buildings()
		if *bi >= len(bs) {
			fmt.Fprintf(os.Stderr, "only %d buildings\n", len(bs))
			os.Exit(2)
		}
		img = floorPlans(bs[*bi])
	} else {
		x0, z0, ext := -*size/2, -*size/2, *size
		if !math.IsNaN(*cx) && !math.IsNaN(*cz) && *view > 0 {
			x0, z0, ext = *cx-*view/2, *cz-*view/2, *view
		}
		img = overview(plan, base, x0, z0, ext, *ppm)
	}
	f, err := os.Create(*out)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	defer f.Close()
	if err := (&png.Encoder{CompressionLevel: png.BestCompression}).Encode(f, img); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

// Hills is a synthetic rolling-hills terrain (also used by the tests): two
// long swells plus a shorter ripple, ±~14 m, max slope ~15 %.
func Hills(seed uint64, k float64) settle.HeightFunc {
	ph := float64(seed%997) * 0.37
	return func(x, z float64) float64 {
		return k * (9*math.Sin(x/170+ph)*math.Cos(z/190-ph) + 4*math.Sin((x+0.6*z)/95+2*ph) + 1.5*math.Sin((x-z)/41+ph))
	}
}

type canvas struct {
	img        *image.RGBA
	x0, z0, pp float64
}

func (c *canvas) px(x, z float64) (int, int) {
	return int((x - c.x0) * c.pp), int((z - c.z0) * c.pp)
}

func (c *canvas) set(i, j int, col color.RGBA) {
	if image.Pt(i, j).In(c.img.Rect) {
		if col.A == 255 {
			c.img.SetRGBA(i, j, col)
			return
		}
		o := c.img.RGBAAt(i, j)
		a := float64(col.A) / 255
		c.img.SetRGBA(i, j, color.RGBA{uint8(float64(o.R)*(1-a) + float64(col.R)*a), uint8(float64(o.G)*(1-a) + float64(col.G)*a), uint8(float64(o.B)*(1-a) + float64(col.B)*a), 255})
	}
}

// poly fills a convex polygon given in world coordinates.
func (c *canvas) poly(pts []settle.Vec2, col color.RGBA) {
	minX, minZ, maxX, maxZ := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
	for _, p := range pts {
		minX, minZ = math.Min(minX, p.X), math.Min(minZ, p.Z)
		maxX, maxZ = math.Max(maxX, p.X), math.Max(maxZ, p.Z)
	}
	i0, j0 := c.px(minX, minZ)
	i1, j1 := c.px(maxX, maxZ)
	for j := j0; j <= j1; j++ {
		for i := i0; i <= i1; i++ {
			q := settle.Vec2{X: c.x0 + (float64(i)+0.5)/c.pp, Z: c.z0 + (float64(j)+0.5)/c.pp}
			in, sign := true, 0.0
			for k := range pts {
				a, b := pts[k], pts[(k+1)%len(pts)]
				cr := b.Sub(a).Cross(q.Sub(a))
				if cr != 0 {
					if sign == 0 {
						sign = cr
					} else if (cr > 0) != (sign > 0) {
						in = false
						break
					}
				}
			}
			if in {
				c.set(i, j, col)
			}
		}
	}
}

func (c *canvas) outline(pts []settle.Vec2, col color.RGBA) {
	for k := range pts {
		c.line(pts[k], pts[(k+1)%len(pts)], col)
	}
}

func (c *canvas) line(a, b settle.Vec2, col color.RGBA) {
	n := int(a.Dist(b)*c.pp*1.5) + 1
	for k := 0; k <= n; k++ {
		p := a.Lerp(b, float64(k)/float64(n))
		i, j := c.px(p.X, p.Z)
		c.set(i, j, col)
	}
}

func (c *canvas) dot(p settle.Vec2, r float64, col color.RGBA) {
	i0, j0 := c.px(p.X-r, p.Z-r)
	i1, j1 := c.px(p.X+r, p.Z+r)
	for j := j0; j <= max(j0, j1); j++ {
		for i := i0; i <= max(i0, i1); i++ {
			c.set(i, j, col)
		}
	}
}

func overview(plan *settle.Plan, base settle.HeightFunc, x0, z0, ext, ppm float64) *image.RGBA {
	n := int(ext * ppm)
	c := &canvas{img: image.NewRGBA(image.Rect(0, 0, n, n)), x0: x0, z0: z0, pp: ppm}
	for j := range n {
		for i := range n {
			x, z := x0+(float64(i)+0.5)/ppm, z0+(float64(j)+0.5)/ppm
			b := base(x, z)
			h := plan.Height(x, z, b)
			var col color.RGBA
			switch plan.Surface(x, z) {
			case settle.SurfaceAsphalt:
				col = color.RGBA{70, 70, 75, 255}
			case settle.SurfaceSidewalk:
				col = color.RGBA{200, 198, 190, 255}
			case settle.SurfaceYard:
				col = color.RGBA{150, 200, 110, 255}
			default:
				g := uint8(clamp(90+h*3, 40, 160))
				col = color.RGBA{30, g, 40, 255}
				if plan.VegetationFactor(x, z) < 1 {
					col = color.RGBA{110, 150, 80, 255}
				}
			}
			// contours every 2 m
			if math.Abs(math.Mod(h+1000, 2)) < 0.12/ppm*2 {
				col = color.RGBA{col.R / 2, col.G / 2, col.B / 2, 255}
			}
			c.img.SetRGBA(i, j, col)
		}
	}
	for _, l := range plan.Lots() {
		cr := l.Box.Corners()
		col := color.RGBA{240, 240, 240, 140}
		if l.Zone == settle.ZonePark {
			col = color.RGBA{255, 220, 0, 200}
		}
		c.outline(cr[:], col)
	}
	for _, b := range plan.Buildings() {
		for _, comp := range b.Components {
			if comp.Kind != settle.KindWall && comp.Kind != settle.KindFoundation && comp.Kind != settle.KindChimney {
				continue
			}
			col := color.RGBA{180, 90, 60, 255}
			if comp.Kind == settle.KindFoundation {
				col = color.RGBA{230, 220, 200, 255}
			}
			if comp.Kind == settle.KindChimney {
				col = color.RGBA{120, 30, 30, 255}
			}
			if comp.Kind == settle.KindWall && comp.Storey > 0 {
				continue
			}
			c.poly(compCorners(b, comp), col)
		}
		for _, comp := range b.Components {
			if comp.Kind == settle.KindDoor {
				c.poly(compCorners(b, comp), color.RGBA{255, 140, 0, 255})
			}
			if comp.Kind == settle.KindWindowGlass && comp.Storey == 0 {
				c.poly(compCorners(b, comp), color.RGBA{60, 200, 255, 255})
			}
		}
	}
	fcol := []color.RGBA{{255, 255, 0, 255}, {120, 70, 20, 255}, {255, 0, 0, 255}, {0, 80, 255, 255}, {255, 255, 255, 255},
		{70, 175, 205, 255}, {212, 100, 70, 255}, {65, 55, 80, 255}}
	for _, f := range plan.PointFeatures() {
		c.dot(settle.Vec2{X: f.Pos[0], Z: f.Pos[2]}, 0.6, fcol[f.Kind])
	}
	for _, p := range plan.Props() {
		c.dot(settle.Vec2{X: p.Pos[0], Z: p.Pos[2]}, 0.3, color.RGBA{255, 0, 255, 255})
	}
	return c.img
}

// compCorners returns a component's footprint corners in world space.
func compCorners(b *settle.Building, comp settle.Component) []settle.Vec2 {
	hx, hz := comp.Size[0]/2, comp.Size[2]/2
	var out []settle.Vec2
	for _, d := range [][2]float64{{-1, -1}, {1, -1}, {1, 1}, {-1, 1}} {
		lx, lz := d[0]*hx, d[1]*hz
		s, c := math.Sincos(comp.Yaw)
		bx := comp.Pos[0] + lx*c + lz*s
		bz := comp.Pos[2] - lx*s + lz*c
		s2, c2 := math.Sincos(b.Yaw)
		out = append(out, settle.Vec2{X: b.Origin[0] + bx*c2 + bz*s2, Z: b.Origin[2] - bx*s2 + bz*c2})
	}
	return out
}

var roomCol = map[settle.RoomType]color.RGBA{
	settle.RoomHall: {235, 230, 210, 255}, settle.RoomLiving: {250, 220, 160, 255}, settle.RoomKitchen: {250, 250, 170, 255},
	settle.RoomDining: {240, 200, 170, 255}, settle.RoomBedroom: {190, 210, 250, 255}, settle.RoomMaster: {170, 190, 245, 255},
	settle.RoomBathroom: {170, 240, 240, 255}, settle.RoomWC: {170, 240, 240, 255}, settle.RoomUtility: {210, 210, 210, 255},
	settle.RoomStudy: {220, 200, 240, 255}, settle.RoomFamily: {250, 210, 190, 255}, settle.RoomGarage: {190, 190, 190, 255},
}

// floorPlans draws every storey of b side by side in building-local axes
// (front = bottom of the image).
func floorPlans(b *settle.Building) *image.RGBA {
	const pp = 40.0
	comps, _ := b.AllComponents(true)
	floors := 0
	for _, r := range b.Rooms {
		floors = max(floors, r.Storey+1)
	}
	w := 2*b.HalfW + 3
	d := 2*b.HalfD + 3
	img := image.NewRGBA(image.Rect(0, 0, int(w*pp)*floors, int(d*pp)))
	for i := range img.Pix {
		img.Pix[i] = 255
	}
	for k := range floors {
		c := &canvas{img: img, x0: -w/2 - float64(k)*w, z0: -d / 2, pp: pp}
		for _, r := range b.Rooms {
			if r.Storey == k {
				c.poly(rectPts(r.X0, r.Z0, r.X1, r.Z1), roomCol[r.Type])
			}
		}
		lo, hi := floorY(k), floorY(k)+2.6
		for _, comp := range comps {
			mn, mx := comp.Min(), comp.Max()
			if mx[1] <= lo+0.01 || mn[1] >= hi-0.01 || comp.Kind == settle.KindFoundation || comp.Kind == settle.KindFloorSlab ||
				comp.Kind == settle.KindRoofPitched || comp.Kind == settle.KindRoofHip {
				continue
			}
			col := color.RGBA{120, 90, 60, 255}
			switch comp.Kind {
			case settle.KindWall:
				col = color.RGBA{40, 40, 40, 255}
				if comp.Size[1] < 2.5 && mn[1] > lo+0.5 {
					col = color.RGBA{120, 120, 120, 255} // lintel
				}
			case settle.KindPartition:
				col = color.RGBA{110, 110, 110, 255}
			case settle.KindDoor:
				col = color.RGBA{255, 120, 0, 255}
			case settle.KindWindowGlass:
				col = color.RGBA{0, 170, 255, 255}
			case settle.KindWindowFrame:
				col = color.RGBA{0, 90, 160, 255}
			case settle.KindStair:
				col = color.RGBA{150, 60, 200, 160}
			case settle.KindBed:
				col = color.RGBA{60, 90, 200, 255}
			case settle.KindSofa:
				col = color.RGBA{200, 60, 60, 255}
			case settle.KindTable:
				col = color.RGBA{140, 90, 40, 255}
			case settle.KindChair:
				col = color.RGBA{200, 140, 60, 255}
			case settle.KindCabinet:
				col = color.RGBA{100, 70, 40, 255}
			case settle.KindFixture:
				col = color.RGBA{230, 230, 255, 255}
			case settle.KindChimney:
				col = color.RGBA{120, 30, 30, 255}
			}
			c.poly(rectPts(mn[0], mn[2], mx[0], mx[2]), col)
			if comp.Kind >= settle.KindFurnitureGeneric && comp.Kind != settle.KindRoofPitched {
				c.outline(rectPts(mn[0], mn[2], mx[0], mx[2]), color.RGBA{0, 0, 0, 255})
			}
		}
	}
	return img
}

func floorY(k int) float64 { return 0.15 + float64(k)*2.85 }

func rectPts(x0, z0, x1, z1 float64) []settle.Vec2 {
	return []settle.Vec2{{X: x0, Z: z0}, {X: x1, Z: z0}, {X: x1, Z: z1}, {X: x0, Z: z1}}
}

func clamp(x, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, x)) }
