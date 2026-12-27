// Package settle plans settlements on top of the natural terrain: site
// selection, a terrain-aware road hierarchy, lot subdivision, graded terrain
// (road beds and building pads), houses as assemblies of physical
// components with generated interiors, street furniture and loose props.
//
// A Plan is computed once per world by NewPlan, deterministically from
// (world.Config, base terrain). After construction it is immutable and every
// query method is safe for concurrent use.
package settle

import (
	"math"

	"ultrareal/core/landscape"
	"ultrareal/core/world"
)

// Option customises NewPlan.
type Option func(*options)

type options struct {
	water func(x, z float64) bool
}

// WithWater supplies the terrain's water mask (true where there is standing
// or running water). Without it the planner treats the lowest
// Config.WaterCoverage fraction of the region (+0.5 m) as potentially wet and
// keeps settlement off it.
func WithWater(f func(x, z float64) bool) Option { return func(o *options) { o.water = f } }

// Plan is the complete settlement plan of a world.
type Plan struct {
	cfg   world.Config
	p     params
	base  HeightFunc
	field landscape.Field // seeded rain shadow on Highland Crossing

	center Vec2
	radius float64
	phase  [2]float64

	roads     []*Road
	lots      []*Lot
	buildings []*Building
	props     []Prop
	features  []PointFeature
	drives    []driveway
	pieces    []meshPiece

	byID          map[world.EntityID]int
	chunkBuilding map[world.ChunkCoord][]int
	chunkProp     map[world.ChunkCoord][]int
	chunkFeature  map[world.ChunkCoord][]int
	chunkPiece    map[world.ChunkCoord][]int

	grade  *gradeIndex
	region *RegionInfo
}

// planner holds construction-time state.
type planner struct {
	*Plan
	seed      uint64
	tg        *terrainGrid
	segs      *segGrid
	water     func(x, z float64) bool
	waterLvl  float64
	districts []district
}

// NewPlan computes the settlement plan for cfg on the natural terrain base.
// The result depends only on (cfg, base, opts) and world.GenVersion.
func NewPlan(cfg world.Config, base HeightFunc, opts ...Option) *Plan {
	var o options
	for _, f := range opts {
		f(&o)
	}
	p := deriveParams(cfg)
	pl := &planner{
		Plan: &Plan{cfg: cfg, p: p, base: base},
		seed: cfg.Seed,
	}
	if cfg.IsCrossing() {
		pl.field = landscape.New(cfg.Seed)
		// Only the inhabited valley needs a planning grid. Sampling the
		// whole 8 km world here would eagerly erode distant mountains.
		pl.p.half = 3200
		pl.tg = newTerrainGrid(base, pl.p.half, 320, 8)
	} else {
		cell := math.Max(8, 2*p.half/400)
		pl.tg = newTerrainGrid(base, p.half, p.half, cell)
	}
	pl.water = o.water
	pl.waterLvl = math.Inf(-1)
	if pl.water == nil && cfg.WaterCoverage > 0 {
		pl.waterLvl = pl.tg.quantile(clamp01(cfg.WaterCoverage)) + 0.5
	}
	pl.segs = newSegGrid(pl.p.half, 32)
	if cfg.IsCrossing() {
		pl.layoutCrossing()
	} else {
		pl.chooseSite()
		pl.layoutRoads()
		pl.connectLoops()
	}
	pl.finalizeRoads()
	pl.subdivide()
	pl.placeBuildings()
	pl.buildGradeIndex()
	pl.placeFeatures()
	pl.placeProps()
	pl.buildRoadMeshes()
	pl.placeParking()
	pl.index()
	return pl.Plan
}

// chooseSite picks the neighbourhood centre: the candidate with the gentlest,
// driest ground, slightly preferring the middle of the world so the
// settlement ends up surrounded by forest.
func (pl *planner) chooseSite() {
	R := pl.p.siteRadius
	pl.radius = R
	rng := newRand(derive(pl.seed, domSite, 0))
	pl.phase = [2]float64{rng.Range(0, 2*math.Pi), rng.Range(0, 2*math.Pi)}
	lim := math.Max(0, pl.p.half-R-60)
	step := math.Max(20, lim/12)
	bestScore := math.Inf(1)
	for z := -lim; z <= lim+1e-9; z += step {
		for x := -lim; x <= lim+1e-9; x += step {
			c := Vec2{x, z}
			var slope, steep, wet, n float64
			for ring := 0; ring <= 4; ring++ {
				r := R * float64(ring) / 4
				k := max(1, ring*6)
				for a := range k {
					q := c.Add(Vec2{r, 0}.Rotate(2 * math.Pi * float64(a) / float64(k)))
					s := pl.tg.grad(q).Len()
					slope += s
					if s > 0.15 {
						steep++
					}
					if pl.isWater(q) {
						wet++
					}
					n++
				}
			}
			score := 10*slope/n + 4*steep/n + 25*wet/n + 0.3*c.Len()/pl.p.half +
				0.05*hash01(derive(pl.seed, domSite, int64(math.Round(x)), int64(math.Round(z))))
			if score < bestScore {
				bestScore, pl.center = score, c
			}
		}
	}
}

// inSite reports whether p lies within k times the (irregular) site radius.
func (pl *planner) inSite(p Vec2, k float64) bool {
	if len(pl.districts) > 0 {
		d := pl.nearestDistrict(p)
		return p.Dist(d.center) < k*d.radius
	}
	d := p.Sub(pl.center)
	th := math.Atan2(d.Z, d.X)
	r := pl.radius * (1 + 0.12*math.Sin(3*th+pl.phase[0]) + 0.07*math.Sin(5*th+pl.phase[1]))
	return d.Len() < k*r
}

// buildable reports whether p is inside the region (minus margin), dry and
// not too steep for streets and houses.
func (pl *planner) buildable(p Vec2, margin float64) bool {
	h := pl.p.half - margin
	if math.Abs(p.X) > h || math.Abs(p.Z) > h {
		return false
	}
	return !pl.isWater(p) && pl.tg.grad(p).Len() < 0.2
}

func (pl *planner) isWater(p Vec2) bool {
	if pl.water != nil {
		return pl.water(p.X, p.Z)
	}
	return pl.tg.at(p) < pl.waterLvl
}

// index builds the per-chunk lookup tables.
func (pl *planner) index() {
	pl.byID = make(map[world.EntityID]int, len(pl.buildings))
	pl.chunkBuilding = map[world.ChunkCoord][]int{}
	for i, b := range pl.buildings {
		pl.byID[b.ID] = i
		c := world.ChunkOf(b.Origin[0], b.Origin[2])
		pl.chunkBuilding[c] = append(pl.chunkBuilding[c], i)
	}
	pl.chunkProp = map[world.ChunkCoord][]int{}
	for i, p := range pl.props {
		c := world.ChunkOf(p.Pos[0], p.Pos[2])
		pl.chunkProp[c] = append(pl.chunkProp[c], i)
	}
	pl.chunkFeature = map[world.ChunkCoord][]int{}
	for i, f := range pl.features {
		c := world.ChunkOf(f.Pos[0], f.Pos[2])
		pl.chunkFeature[c] = append(pl.chunkFeature[c], i)
	}
	pl.chunkPiece = map[world.ChunkCoord][]int{}
	for i, mp := range pl.pieces {
		pl.chunkPiece[mp.chunk] = append(pl.chunkPiece[mp.chunk], i)
	}
}

// ---------------------------------------------------------------------------
// Queries.

// Config returns the configuration the plan was built from.
func (p *Plan) Config() world.Config { return p.cfg }

// Center returns the centre of the neighbourhood.
func (p *Plan) Center() Vec2 { return p.center }

// Roads returns the road network (shared, read-only).
func (p *Plan) Roads() []*Road { return p.roads }

// Lots returns all lots (shared, read-only).
func (p *Plan) Lots() []*Lot { return p.lots }

// Buildings returns all buildings (shared, read-only).
func (p *Plan) Buildings() []*Building { return p.buildings }

// Building returns the building with the given id, or nil.
func (p *Plan) Building(id world.EntityID) *Building {
	if i, ok := p.byID[id]; ok {
		return p.buildings[i]
	}
	return nil
}

// BuildingsIn returns the buildings whose origin lies in chunk c, in plan order.
func (p *Plan) BuildingsIn(c world.ChunkCoord) []*Building {
	idx := p.chunkBuilding[c]
	out := make([]*Building, len(idx))
	for i, k := range idx {
		out[i] = p.buildings[k]
	}
	return out
}

// PropsIn returns the generated props whose original position lies in chunk c.
func (p *Plan) PropsIn(c world.ChunkCoord) []Prop {
	idx := p.chunkProp[c]
	out := make([]Prop, len(idx))
	for i, k := range idx {
		out[i] = p.props[k]
	}
	return out
}

// Props returns all generated props (shared, read-only).
func (p *Plan) Props() []Prop { return p.props }

// PointFeaturesIn returns the fixed street features located in chunk c.
func (p *Plan) PointFeaturesIn(c world.ChunkCoord) []PointFeature {
	idx := p.chunkFeature[c]
	out := make([]PointFeature, len(idx))
	for i, k := range idx {
		out[i] = p.features[k]
	}
	return out
}

// PointFeatures returns all fixed street features (shared, read-only).
func (p *Plan) PointFeatures() []PointFeature { return p.features }
