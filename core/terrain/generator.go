// Package terrain generates deterministic terrain.
//
// The generated height is a pure function of (x, z) for a given world
// Config: H(x,z) = base(x,z) + detail(x,z) + erosion(x,z) - channel(x,z).
//
//   - base: continental swell, domain-warped ridged mountains under a
//     low-frequency mountain mask, and hills (analytic noise).
//   - erosion: hydraulic (implicit stream-power with flow routing over a
//     depression-filled surface) + thermal (talus) + hillslope diffusion,
//     computed on fixed 2048 m regions at 16 m resolution with padding and
//     blended with a smooth partition of unity, so the result does not
//     depend on which chunk asked first and is continuous across regions.
//   - channel: river/stream beds carved where the routed upstream area is
//     large, following the drainage computed in the regions.
//   - detail: small-scale roughness, damped in channels.
//
// Sea level is 0: base heights are shifted so that the requested fraction of
// the playable area lies below 0 (Config.WaterCoverage).
//
// Bit-exact determinism holds within one build (same binary, any goroutine
// schedule or generation order). Different CPU architectures may differ in
// the last bits because the Go compiler may fuse multiply-adds.
package terrain

import (
	"context"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/seed"
	"ultrareal/core/world"
)

// params are the generation constants derived from a Config.
type params struct {
	cfg world.Config

	sContinent, sMask, sWarpX, sWarpZ, sMountain, sHills, sDetail, sDetail2, sJitter uint64

	continentAmp float64
	mountainAmp  float64
	hillAmp      float64
	detailAmp    float64
	maskBias     float64

	seaOffset float64 // subtracted from raw base so that sea level is 0
	hasSea    bool

	// erosion
	grid         regionGrid
	erodeIters   int
	streamK      float64 // stream-power coefficient (per iteration)
	talus        float64 // max stable height difference per meter (thermal)
	thermalRate  float64
	diffusion    float64 // explicit diffusion coefficient per iteration (<= 0.2)
	infill       float64 // fraction of each depression filled with sediment
	channelStart float64 // log2(upstream cells) where channels begin
	channelDepth float64 // max carved depth (m)
	rain         float64 // relative precipitation 0.3..1.5

	// surface
	alpineStart float64 // altitude (m) where rock/bare ground starts dominating
	baseMoist   float64
}

func newParams(cfg world.Config) params {
	cfg = cfg.Normalized()
	s := cfg.Seed
	elev, age, clim := cfg.TerrainElevation, cfg.GeologicalAge, cfg.Climate
	p := params{
		cfg:        cfg,
		sContinent: seed.Derive(s, seed.Continents, 0),
		sMask:      seed.Derive(s, seed.Terrain, 1),
		sWarpX:     seed.Derive(s, seed.Terrain, 2),
		sWarpZ:     seed.Derive(s, seed.Terrain, 3),
		sMountain:  seed.Derive(s, seed.Terrain, 4),
		sHills:     seed.Derive(s, seed.Terrain, 5),
		sDetail:    seed.Derive(s, seed.Terrain, 6),
		sDetail2:   seed.Derive(s, seed.Terrain, 7),
		sJitter:    seed.Derive(s, seed.Rivers, 0),

		continentAmp: 30 + 170*elev,
		mountainAmp:  (60 + 1100*elev*elev) * (1 - 0.55*age),
		hillAmp:      (6 + 55*elev) * (1 - 0.35*age),
		detailAmp:    (0.35 + 1.4*(1-age)) * (0.4 + elev),
		maskBias:     0.55 - 0.5*elev,

		erodeIters:   12 + int(math.Round(16*age)),
		streamK:      0.006 * (0.5 + clim),
		talus:        math.Tan((42 - 12*age) * math.Pi / 180),
		thermalRate:  0.25,
		diffusion:    0.01 + 0.05*age,
		infill:       0.88 + 0.08*age,
		channelStart: 10.5 - 1.5*clim,
		channelDepth: 1.5 + 3*clim,
		rain:         0.4 + 1.1*clim,

		alpineStart: 250 + 1600*clim,
		baseMoist:   0.2 + 0.6*clim,
	}
	p.grid = newRegionGrid(DefaultRegionCell)
	p.seaOffset, p.hasSea = p.computeSeaLevel()
	return p
}

// rawBase is the analytic large-scale height before the sea-level shift.
func (p *params) rawBase(x, z float64) float64 {
	cont := fbm(p.sContinent, x/16000, z/16000, 3, 0.5)
	h := cont * p.continentAmp

	// Mountain belts: low-frequency mask, ridged noise with domain warping.
	mask := smoothstep(p.maskBias-0.25, p.maskBias+0.35, 0.5+0.5*fbm(p.sMask, x/11000, z/11000, 2, 0.5))
	if mask > 0 {
		wx := fbm(p.sWarpX, x/2600, z/2600, 2, 0.5) * 700
		wz := fbm(p.sWarpZ, x/2600, z/2600, 2, 0.5) * 700
		r := ridged(p.sMountain, (x+wx)/3600, (z+wz)/3600, 5, 0.5)
		h += mask * r * r * 1.3 * p.mountainAmp // pure uplift: no inland basins below sea level
	}
	h += fbm(p.sHills, x/900, z/900, 4, 0.45) * p.hillAmp * (1 - 0.5*mask)
	return h
}

// base is rawBase shifted so that sea level is 0.
func (p *params) base(x, z float64) float64 { return p.rawBase(x, z) - p.seaOffset }

// detail is small-scale roughness (not resolved by the erosion grid).
func (p *params) detail(x, z float64) float64 {
	return fbm(p.sDetail, x/48, z/48, 3, 0.5)*p.detailAmp + fbm(p.sDetail2, x/9, z/9, 2, 0.5)*p.detailAmp*0.12
}

// computeSeaLevel samples the playable area (or a 32 km window for unbounded
// worlds) on a fixed 64x64 grid and returns the raw height below which
// WaterCoverage of the samples lie.
func (p *params) computeSeaLevel() (float64, bool) {
	size := p.cfg.SizeM
	if size <= 0 {
		size = 32000
	}
	const n = 64
	hs := make([]float64, 0, n*n)
	for j := 0; j < n; j++ {
		for i := 0; i < n; i++ {
			x := (float64(i)+0.5)/n*size - size/2
			z := (float64(j)+0.5)/n*size - size/2
			hs = append(hs, p.rawBase(x, z))
		}
	}
	slices.Sort(hs)
	wc := p.cfg.WaterCoverage
	if wc <= 0 {
		// No sea: put sea level well below the lowest sampled point.
		return hs[0] - 50, false
	}
	k := int(math.Round(wc * float64(len(hs)-1)))
	return hs[k], true
}

// Options tune a Generator. The zero value is valid.
type Options struct {
	// RegionCache is the number of erosion regions kept in memory (each about
	// 1.2 MB). Default 32.
	RegionCache int
	// ErosionIterations overrides the erosion iteration count derived from
	// GeologicalAge (0 = derived). It changes the generated world, so it is
	// meant for tests and previews only, never for saved worlds.
	ErosionIterations int
	// RegionCellM overrides the erosion grid resolution (0 = 16 m). Must
	// divide 512. Like ErosionIterations it changes the world: tests only.
	RegionCellM float64
}

// Generator produces terrain for one world. It is safe for concurrent use.
type Generator struct {
	p       params
	regions *regionCache
}

// New returns a generator for cfg. cfg must be valid (see Config.Validate).
func New(cfg world.Config, opt Options) (*Generator, error) {
	if err := cfg.Validate(); err != nil {
		return nil, fmt.Errorf("terrain: %w", err)
	}
	if opt.RegionCache <= 0 {
		opt.RegionCache = 32
	}
	g := &Generator{p: newParams(cfg)}
	if opt.RegionCellM > 0 {
		if q := regionPadM / opt.RegionCellM; q != math.Trunc(q) || opt.RegionCellM > regionPadM {
			return nil, fmt.Errorf("terrain: RegionCellM %g must divide %g", opt.RegionCellM, regionPadM)
		}
		g.p.grid = newRegionGrid(opt.RegionCellM)
	}
	if opt.ErosionIterations > 0 {
		g.p.erodeIters = opt.ErosionIterations
	}
	g.regions = newRegionCache(opt.RegionCache, g.computeRegion)
	return g, nil
}

// Config returns the (normalized) config the generator was built from.
func (g *Generator) Config() world.Config { return g.p.cfg }

// HasSea reports whether the world has a sea (at height 0).
func (g *Generator) HasSea() bool { return g.p.hasSea }

// Sample is everything the generator knows about one ground position.
type Sample struct {
	Height   float64 // generated ground height (m), sea level = 0
	Channel  float64 // 0..1 river/stream bed intensity
	FlowLog2 float64 // log2 of upstream area in 16 m cells
	Lake     float64 // lake surface height, NaN if no lake here
	Moisture float64 // 0..1
}

// Height returns the generated height at (x, z), without edits or
// settlement modifications.
func (g *Generator) Height(ctx context.Context, x, z float64) (float64, error) {
	s, err := g.Sample(ctx, x, z)
	return s.Height, err
}

// IsWater reports whether the generated ground at (x, z) is wet: a river or
// stream bed, the sea shore below 0.15 m, or within 0.15 m of a lake
// surface. It is the test that sets the TERRAIN wet bit, without edits or
// settlement modifications, so a settlement planner can keep off water.
func (g *Generator) IsWater(ctx context.Context, x, z float64) (bool, error) {
	s, err := g.Sample(ctx, x, z)
	if err != nil {
		return false, err
	}
	return s.Channel > 0.5 || (g.p.hasSea && s.Height < 0.15) || (!math.IsNaN(s.Lake) && s.Height < s.Lake+0.15), nil
}

// Sample evaluates the generator at one point. It may compute erosion
// regions (tens to hundreds of ms on a cold cache); ctx bounds the wait.
func (g *Generator) Sample(ctx context.Context, x, z float64) (Sample, error) {
	var rs regionSet
	if err := g.acquire(ctx, x, z, x, z, &rs); err != nil {
		return Sample{}, err
	}
	return g.sampleWith(&rs, x, z), nil
}

// regionSet holds the (up to 3x3) regions a rectangle needs.
type regionSet struct {
	rx0, rz0 int64
	nx, nz   int
	r        [3][3]*region
}

// regionSpan returns the region-node interval [i0, i1] whose blend weights
// cover coordinate interval [a, b].
func regionSpan(a, b float64) (int64, int64) {
	return int64(math.Floor(a/RegionSize - 0.5)), int64(math.Floor(b/RegionSize-0.5)) + 1
}

func (g *Generator) acquire(ctx context.Context, x0, z0, x1, z1 float64, rs *regionSet) error {
	ax, bx := regionSpan(x0, x1)
	az, bz := regionSpan(z0, z1)
	nx, nz := int(bx-ax+1), int(bz-az+1)
	if nx > 3 || nz > 3 {
		return fmt.Errorf("terrain: area too large for one region set")
	}
	*rs = regionSet{rx0: ax, rz0: az, nx: nx, nz: nz}
	for j := 0; j < nz; j++ {
		for i := 0; i < nx; i++ {
			r, err := g.regions.get(ctx, ax+int64(i), az+int64(j))
			if err != nil {
				return err
			}
			rs.r[j][i] = r
		}
	}
	return nil
}

// blend weights of region node interval: smooth partition of unity.
func blendW(t float64) float64 { return t * t * (3 - 2*t) }

// lakeMinDepth is the blended depression depth (m) above which a sample is
// under standing water.
const lakeMinDepth = 0.4

func (g *Generator) sampleWith(rs *regionSet, x, z float64) Sample {
	p := &g.p
	fx, fz := x/RegionSize-0.5, z/RegionSize-0.5
	ix, iz := math.Floor(fx), math.Floor(fz)
	tx, tz := blendW(fx-ix), blendW(fz-iz)
	ox, oz := int(int64(ix)-rs.rx0), int(int64(iz)-rs.rz0)

	var height, flow, fill float64
	for j := 0; j < 2; j++ {
		wz := tz
		if j == 0 {
			wz = 1 - tz
		}
		if wz == 0 {
			continue
		}
		for i := 0; i < 2; i++ {
			wx := tx
			if i == 0 {
				wx = 1 - tx
			}
			w := wx * wz
			if w == 0 {
				continue
			}
			r := rs.r[oz+j][ox+i]
			d, f, l := r.interp(x, z)
			height += w * d
			flow += w * f
			fill += w * l
		}
	}
	// The large-scale shape comes from the (blended) erosion grids, which
	// sample the analytic base every RegionCell; only detail is evaluated
	// per sample.
	h := height
	// Standing water where the blended depression depth is significant; the
	// surface is the smooth eroded ground plus that depth (flat inside one
	// region, blending smoothly where regions overlap).
	lake := math.NaN()
	if fill > lakeMinDepth {
		lake = h + fill
	}
	inLake := smoothstep(0.1, 1, fill)
	ch := smoothstep(p.channelStart, p.channelStart+1.5, flow) * (1 - inLake)
	if ch > 0 {
		depth := clamp((flow-p.channelStart+1)*0.5, 0, 1) * p.channelDepth
		h -= ch * depth
	}
	h += p.detail(x, z) * (1 - 0.8*ch) * (1 - 0.7*inLake)
	moist := p.baseMoist + 0.07*(flow-4) + 0.4*ch
	if !math.IsNaN(lake) && h < lake+1 {
		moist += 0.3
	}
	if p.hasSea && h < 2 {
		moist += 0.2
	}
	return Sample{Height: h, Channel: ch, FlowLog2: flow, Lake: lake, Moisture: clamp01(moist)}
}
