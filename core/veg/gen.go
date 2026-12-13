// Package veg places vegetation deterministically: per chunk, as a pure
// function of (Config, chunk) plus the stored destroyed-plant deltas.
//
// Placement uses world-aligned candidate grids per layer (trees, shrubs,
// ground cover): each grid cell holds one jittered candidate whose
// attributes come from a hash of the cell's world coordinates. A candidate
// exists with a probability given by the density knob, the habitat
// (temperature after the altitude lapse rate, moisture, slope, water,
// tree line), the forest-stand structure (low-frequency noise: dense stands,
// glades, riparian strips) and the settlement vegetation factor. Within the
// tree and shrub layers an existing candidate is suppressed when an
// existing neighbour with a higher hash priority lies closer than the mean
// spacing of both species; this one-pass local rule yields a blue-noise
// pattern whose minimum distance holds across chunk borders and which does
// not depend on generation order.
package veg

import (
	"context"
	"errors"
	"fmt"
	"math"
	"slices"
	"sync"

	"ultrareal/core/env"
	"ultrareal/core/landscape"
	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// Grid and lattice geometry (meters).
const (
	chunkM = world.ChunkSizeM

	// habitat lattice: terrain samples every latStep, latMargin beyond the chunk
	latStep   = 4.0
	latMargin = 12.0
	latN      = int((chunkM+2*latMargin)/latStep) + 1

	// settlement lattice: coarser, wider (blurred for edge thinning)
	setStep   = 8.0
	setMargin = 32.0
	setN      = int((chunkM+2*setMargin)/setStep) + 1

	treeCell   = 2.5
	shrubCell  = 2.0
	groundCell = 1.5

	treeClearM   = 1.2 // trees: settlement factor must be > 0 this far around the trunk
	shrubTrunkM  = 1.0 // no shrub this close to a tree candidate
	groundTrunkM = 0.6 // no ground plant this close to a tree/shrub candidate
)

// lodRank: at LOD l a non-tree plant is emitted when its rank is below
// lodRank[l]; trees are always emitted. Because non-trees are sorted by
// rank after the trees, every LOD's list is a prefix of the LOD 0 list.
var lodRank = [4]float32{2, 0.3, 0.06, -1}

// TerrainSampler is what the generator needs from the terrain (implemented
// by *terrain.Generator).
type TerrainSampler interface {
	Sample(ctx context.Context, x, z float64) (terrain.Sample, error)
	// SampleRect samples a regular grid in one batch, bit-identical to
	// Sample at every grid position.
	SampleRect(ctx context.Context, r terrain.Rect, dst []terrain.Sample) ([]terrain.Sample, error)
}

// Options configure a Generator.
type Options struct {
	// Factor is the settlement vegetation factor at a world position: 0
	// where cleared (roads, driveways, buildings), small in yards and parks,
	// 1 on natural ground (settle.Plan.VegetationFactor). Nil means no
	// settlement (factor 1 everywhere). Must be safe for concurrent use.
	Factor func(x, z float64) float64
	// PlacementCache is the number of chunk placements kept for reuse
	// (0 = DefaultPlacementCache, negative disables the cache).
	PlacementCache int
}

// Generator places vegetation for one world. It is safe for concurrent use.
type Generator struct {
	cfg       world.Config
	terr      TerrainSampler
	factor    func(x, z float64) float64
	species   []Species
	cl        env.Climate
	treeLine  float64 // warmest-season mean 10 C (trees)
	shrubLine float64 // warmest-season mean 4 C (dwarf shrubs)
	plantLine float64 // warmest-season mean 1 C (grasses, sedges); above: bare
	lineFade  float64 // vertical transition below each line, m
	hasSea    bool
	crossing  bool
	field     landscape.Field

	density float64 // VegetationDensity
	theta   float64 // stand threshold from the density knob

	// pointSampling selects the original per-point terrain sampling of the
	// habitat lattice (tests prove the batched path bit-identical to it).
	pointSampling bool

	sLayer  [numLayers]uint64
	sCover  uint64
	sPatch  uint64
	scratch sync.Pool
	cache   *placeCache // nil = disabled
}

// NewGenerator returns a vegetation generator. terr is the unmodified
// generated terrain (habitat only depends on it, never on edits).
func NewGenerator(cfg world.Config, terr TerrainSampler, hasSea bool, opts Options) (*Generator, error) {
	if terr == nil {
		return nil, errors.New("veg: nil terrain")
	}
	if err := cfg.Validate(); err != nil {
		return nil, fmt.Errorf("veg: %w", err)
	}
	cfg = cfg.Normalized()
	cl := env.NewClimate(cfg)
	g := &Generator{
		cfg: cfg, terr: terr, factor: opts.Factor, species: SpeciesTable(),
		cl: cl, treeLine: cl.TreeLineM(), hasSea: hasSea,
		shrubLine: (cl.WarmestMeanC() - 4) / env.LapseRate,
		plantLine: (cl.WarmestMeanC() - 1) / env.LapseRate,
		lineFade:  300,
		density:   cfg.VegetationDensity,
		theta:     0.45 - 1.1*cfg.VegetationDensity,
		sCover:    seed.Derive(cfg.Seed, seed.Vegetation, -1),
		sPatch:    seed.Derive(cfg.Seed, seed.Vegetation, -2),
	}
	if cfg.IsCrossing() {
		// The range compresses woodland, scrub and alpine meadow into
		// a few hundred metres. A colder climate can lower these limits.
		g.crossing, g.field = true, landscape.New(cfg.Seed)
		g.treeLine = min(g.treeLine, 350)
		g.shrubLine = min(g.shrubLine, 415)
		g.plantLine = min(g.plantLine, 475)
		g.lineFade = 110
	}
	for l := range g.sLayer {
		g.sLayer[l] = seed.Derive(cfg.Seed, seed.Vegetation, -10-int64(l))
	}
	switch n := opts.PlacementCache; {
	case n == 0:
		g.cache = newPlaceCache(DefaultPlacementCache)
	case n > 0:
		g.cache = newPlaceCache(n)
	}
	return g, nil
}

// Species returns the species table (index = ID).
func (g *Generator) Species() []Species { return g.species }

// site is the habitat at one position (interpolated from the lattice).
// Species patch values are interpolated on demand (patchAt): a candidate
// usually needs only a few of them.
type site struct {
	h, moist, ch, dry, cover float64
	gx, gz                   float64 // height gradient
	a, b, c, d               *latNode
	w00, w10, w01, w11       float64
	sPatch                   uint64
}

// patchAt is the species patch noise of species k at the site (bilinear,
// like every other site field). The nodes' noise is computed on first use:
// only species that are suitable somewhere near a candidate ever need it
// (in a temperate forest about half of the tree species never do).
func (st *site) patchAt(k uint16) float64 {
	return st.w00*st.a.patchOf(st.sPatch, k) + st.w10*st.b.patchOf(st.sPatch, k) +
		st.w01*st.c.patchOf(st.sPatch, k) + st.w11*st.d.patchOf(st.sPatch, k)
}

// latNode holds per-node habitat data.
type latNode struct {
	h, moist, ch, dry, cover float64
	x, z                     float64 // world position
	have                     uint32  // bit k: patch[k] computed
	patch                    [numSpecies]float64
}

var _ [32 - numSpecies]byte // latNode.have holds one bit per species

// patchOf returns the patch noise of species k at the node, computing it
// on first use (the same function of the node position as an eager pass).
func (n *latNode) patchOf(sPatch uint64, k uint16) float64 {
	if n.have&(1<<k) == 0 {
		n.patch[k] = gnoise(sPatch+uint64(k)*0x9e3779b97f4a7c15, n.x/160, n.z/160)
		n.have |= 1 << k
	}
	return n.patch[k]
}

// cand is one grid candidate.
type cand struct {
	x, z    float64
	prio    uint64
	rank    float32
	yaw     float32
	scale   float32
	species uint16
	exists  bool
}

// grid is the candidate grid of one layer around a chunk.
type grid struct {
	ix0, iz0 int64
	nx, nz   int
	c        []cand
}

func (gr *grid) at(ix, iz int64) *cand {
	i, j := int(ix-gr.ix0), int(iz-gr.iz0)
	if i < 0 || j < 0 || i >= gr.nx || j >= gr.nz {
		return nil
	}
	return &gr.c[j*gr.nx+i]
}

// scratch is the reusable per-call working set.
type scratch struct {
	samp   [latN * latN]terrain.Sample
	lat    [latN * latN]latNode
	set    [setN * setN]float64
	blur   [setN * setN]float64
	tmp    [setN * setN]float64
	grids  [numLayers]grid
	others []plantRec
	sPatch uint64 // species patch seed of the generator that filled lat
	pl     placement
}

type plantRec struct {
	p    proto.Plant
	rank float32
	key  uint64
}

func (g *Generator) getScratch() *scratch {
	if s, ok := g.scratch.Get().(*scratch); ok {
		return s
	}
	return &scratch{}
}

// Count returns the number of plants of chunk c at LOD 0 (the valid range
// of vegetation indices).
func (g *Generator) Count(ctx context.Context, c world.ChunkCoord) (int, error) {
	n := 0
	err := g.withPlacement(ctx, c, lodRank[0], false, func(pl *placement) { n = len(pl.recs) })
	return n, err
}

// AppendChunk appends the VEGETATION records of chunk c at the given LOD to
// dst. heights is the chunk's TERRAIN section (final graded heights with
// settlement grading and edits, at this LOD); y is interpolated from it so
// plants sit on the surface the client renders. If heights is nil, y comes
// from the unmodified terrain. destroyed marks plants by LOD-0 index.
// Steady state allocates nothing (scratch buffers and cache entries are
// recycled and dst is reused when large enough).
func (g *Generator) AppendChunk(ctx context.Context, c world.ChunkCoord, lod uint8, heights *proto.Terrain, destroyed *Destroyed, dst []proto.Plant) ([]proto.Plant, error) {
	if lod > 3 {
		return dst, fmt.Errorf("veg: lod %d", lod)
	}
	lim := lodRank[lod]
	err := g.withPlacement(ctx, c, lim, heights == nil, func(pl *placement) {
		dst = pl.emit(c, lim, heights, destroyed, dst)
	})
	return dst, err
}

// placed is one plant of a placement: everything AppendChunk emits except
// the height from the TERRAIN section and the destroyed state.
type placed struct {
	wx, wz float64     // world position
	p      proto.Plant // species, yaw, scale (Pos is rewritten at emit)
	latY   float32     // y from the habitat lattice (used when heights is nil)
	rank   float32     // LOD rank (others); trees are always emitted
}

// placement is the placed vegetation of one chunk: the in-chunk trees in
// grid order, then shrubs and ground plants in rank order. Built with
// limit lim it holds every non-tree with rank < lim, so it serves every
// LOD whose limit is <= lim (each LOD's list is a prefix).
type placement struct {
	lim   float32
	hasY  bool // recs carry latY
	trees int
	recs  []placed
}

// emit appends the plants of the placement for LOD limit lim (<= pl.lim).
func (pl *placement) emit(c world.ChunkCoord, lim float32, heights *proto.Terrain, destroyed *Destroyed, dst []proto.Plant) []proto.Plant {
	n := pl.trees
	for n < len(pl.recs) && pl.recs[n].rank < lim {
		n++
	}
	x0, z0 := c.Origin()
	dst = slices.Grow(dst, n)
	for i := range n {
		r := &pl.recs[i]
		p := r.p
		p.Pos[0], p.Pos[2] = float32(r.wx-x0), float32(r.wz-z0)
		if heights != nil {
			p.Pos[1] = heightAt(heights, r.wx-x0, r.wz-z0)
		} else {
			p.Pos[1] = r.latY
		}
		if destroyed.Has(uint32(i)) {
			p.State = 1
		}
		dst = append(dst, p)
	}
	return dst
}

// build fills pl from the placed scratch of chunk c (place with limit lim;
// shrubs of rank >= lim are never emitted from it and are left out). The
// lattice heights are only computed when withY (AppendChunk without a
// TERRAIN section; the engine always passes one).
func (pl *placement) build(c world.ChunkCoord, s *scratch, lim float32, withY bool) {
	x0, z0 := c.Origin()
	pl.lim, pl.hasY, pl.trees, pl.recs = lim, withY, 0, pl.recs[:0]
	add := func(p proto.Plant, wx, wz float64, rank float32) {
		r := placed{wx: wx, wz: wz, p: p, rank: rank}
		if withY {
			r.latY = float32(s.siteAt(x0, z0, wx, wz).h)
		}
		pl.recs = append(pl.recs, r)
	}
	tr := &s.grids[LayerTree]
	for i := range tr.c {
		cd := &tr.c[i]
		if cd.exists && inChunk(c, cd.x, cd.z) {
			add(proto.Plant{Species: cd.species, Yaw: cd.yaw, Scale: cd.scale}, cd.x, cd.z, 0)
		}
	}
	pl.trees = len(pl.recs)
	for i := range s.others {
		r := &s.others[i]
		if r.rank >= lim {
			break // sorted by rank
		}
		add(r.p, x0+float64(r.p.Pos[0]), z0+float64(r.p.Pos[2]), r.rank)
	}
}

// withPlacement calls fn with the placement of chunk c for LOD limit lim
// (with lattice heights when withY): from the placement cache when it
// holds the chunk with a limit >= lim, otherwise freshly placed (and then
// cached). fn must not retain pl.
func (g *Generator) withPlacement(ctx context.Context, c world.ChunkCoord, lim float32, withY bool, fn func(pl *placement)) error {
	if g.cache != nil && g.cache.use(c, lim, withY, fn) {
		return nil
	}
	place := lim
	if g.cache != nil && lim > 0 {
		// Shrubs are placed fully at every limit > 0, so the LOD 0 placement
		// costs little more than a LOD 1 or 2 one and serves the chunk's
		// later LOD 0 request (the usual next step while approaching it).
		place = lodRank[0]
	}
	s := g.getScratch()
	defer g.scratch.Put(s)
	if err := g.place(ctx, c, s, place); err != nil {
		return err
	}
	s.pl.build(c, s, place, withY)
	fn(&s.pl)
	if g.cache != nil {
		g.cache.put(c, &s.pl)
	}
	return nil
}

func inChunk(c world.ChunkCoord, x, z float64) bool {
	x0, z0 := c.Origin()
	return x >= x0 && x < x0+chunkM && z >= z0 && z < z0+chunkM
}

// heightAt bilinearly interpolates a TERRAIN section at chunk-local (lx, lz).
func heightAt(t *proto.Terrain, lx, lz float64) float32 {
	n := int(t.N)
	if n < 2 || len(t.Heights) < n*n {
		return 0
	}
	cell := chunkM / float64(n-1)
	fx, fz := lx/cell, lz/cell
	i, j := min(int(fx), n-2), min(int(fz), n-2)
	i, j = max(i, 0), max(j, 0)
	tx, tz := float32(fx-float64(i)), float32(fz-float64(j))
	h := t.Heights
	a := h[j*n+i] + (h[j*n+i+1]-h[j*n+i])*tx
	b := h[(j+1)*n+i] + (h[(j+1)*n+i+1]-h[(j+1)*n+i])*tx
	return a + (b-a)*tz
}

// ---------------------------------------------------------------- placement

// place fills s with the habitat lattice and the candidate grids of chunk c,
// and s.others with the chunk's shrubs and ground plants sorted by rank.
// Only non-trees with rank < lim are placed: ground plants are rejected by
// rank before any habitat work (they never influence other plants), and
// below LOD 2 no shrubs or ground plants are emitted at all. Shrubs are
// placed fully (they suppress each other) and filtered later.
func (g *Generator) place(ctx context.Context, c world.ChunkCoord, s *scratch, lim float32) error {
	x0, z0 := c.Origin()
	if err := g.fillLattice(ctx, x0, z0, s); err != nil {
		return err
	}
	g.fillSettlement(x0, z0, s)

	// Trees: candidates out to the conflict radius around the chunk.
	tr := g.layerGrid(s, LayerTree, x0, z0, treeCell, maxTreeSpacing)
	for i := range tr.c {
		g.treeCandidate(x0, z0, s, &tr.c[i])
	}
	g.suppress(tr, treeCell, maxTreeSpacing, func(cd *cand) bool { return inChunk(c, cd.x, cd.z) })

	s.others = s.others[:0]
	if lim <= 0 {
		s.grids[LayerShrub].c = s.grids[LayerShrub].c[:0]
		s.grids[LayerGround].c = s.grids[LayerGround].c[:0]
		return nil
	}
	sh := g.layerGrid(s, LayerShrub, x0, z0, shrubCell, maxShrubSpacing)
	for i := range sh.c {
		g.shrubCandidate(x0, z0, s, &sh.c[i], tr)
	}
	g.suppress(sh, shrubCell, maxShrubSpacing, func(cd *cand) bool { return inChunk(c, cd.x, cd.z) })

	gr := g.layerGrid(s, LayerGround, x0, z0, groundCell, 0)
	for i := range gr.c {
		if rankOf(gr.c[i].prio) < lim {
			g.groundCandidate(x0, z0, s, &gr.c[i], tr, sh)
		}
	}

	for _, l := range [...]Layer{LayerShrub, LayerGround} {
		lg := &s.grids[l]
		for i := range lg.c {
			cd := &lg.c[i]
			if !cd.exists || !inChunk(c, cd.x, cd.z) {
				continue
			}
			s.others = append(s.others, plantRec{
				p:    proto.Plant{Species: cd.species, Yaw: cd.yaw, Scale: cd.scale, Pos: [3]float32{float32(cd.x - x0), 0, float32(cd.z - z0)}},
				rank: cd.rank, key: uint64(l)<<32 | uint64(i),
			})
		}
	}
	slices.SortFunc(s.others, func(a, b plantRec) int {
		switch {
		case a.rank < b.rank:
			return -1
		case a.rank > b.rank:
			return 1
		case a.key < b.key:
			return -1
		case a.key > b.key:
			return 1
		}
		return 0
	})
	return nil
}

// fillLattice samples the unmodified terrain and the stand noises on the
// world-aligned habitat lattice around the chunk. The terrain is sampled in
// one batch (terrain.Generator.SampleRect: one region lookup for the whole
// lattice, bit-identical to per-point Sample calls).
func (g *Generator) fillLattice(ctx context.Context, x0, z0 float64, s *scratch) error {
	lx0, lz0 := x0-latMargin, z0-latMargin
	if g.pointSampling {
		for j := 0; j < latN; j++ {
			for i := 0; i < latN; i++ {
				sm, err := g.terr.Sample(ctx, lx0+float64(i)*latStep, lz0+float64(j)*latStep)
				if err != nil {
					return fmt.Errorf("veg: terrain sample: %w", err)
				}
				s.samp[j*latN+i] = sm
			}
		}
	} else if _, err := g.terr.SampleRect(ctx, terrain.Rect{X0: lx0, Z0: lz0, Step: latStep, NX: latN, NZ: latN}, s.samp[:]); err != nil {
		return fmt.Errorf("veg: terrain sample: %w", err)
	}
	for j := 0; j < latN; j++ {
		for i := 0; i < latN; i++ {
			x, z := lx0+float64(i)*latStep, lz0+float64(j)*latStep
			sm := &s.samp[j*latN+i]
			n := &s.lat[j*latN+i]
			n.h, n.moist, n.ch = sm.Height, sm.Moisture, sm.Channel
			dry := 10.0 // height above standing water (clamped)
			if g.hasSea {
				dry = min(dry, sm.Height)
			}
			if !math.IsNaN(sm.Lake) {
				dry = min(dry, sm.Height-sm.Lake)
			}
			n.dry = max(-10, dry)
			// Stand structure: large stands and glades plus smaller gaps.
			n.cover = 1.6 * (0.7*fbm(g.sCover, x/280, z/280, 3, 0.5) + 0.3*fbm(g.sCover+1, x/70, z/70, 2, 0.5))
			if g.crossing {
				// Shift stand probability on the same world lattice as soil
				// moisture. Keep local glades, woodland edges and stream banks.
				c := g.field.At(x, z)
				n.cover += 0.73*c.Forest - 0.58 - 0.42*c.Ridge - 0.65*float64(sm.Aridity)
			}
			n.x, n.z, n.have = x, z, 0 // species patch noise: on demand (patchOf)
		}
	}
	s.sPatch = g.sPatch
	return nil
}

// fillSettlement samples the settlement factor on the coarse lattice and
// blurs it (binomial 5x5 over +-16 m) for edge thinning.
func (g *Generator) fillSettlement(x0, z0 float64, s *scratch) {
	if g.factor == nil {
		return
	}
	sx0, sz0 := x0-setMargin, z0-setMargin
	for j := 0; j < setN; j++ {
		for i := 0; i < setN; i++ {
			s.set[j*setN+i] = clamp01(g.factor(sx0+float64(i)*setStep, sz0+float64(j)*setStep))
		}
	}
	w := [5]float64{1, 4, 6, 4, 1}
	for j := 0; j < setN; j++ {
		for i := 0; i < setN; i++ {
			sum, ws := 0.0, 0.0
			for k := -2; k <= 2; k++ {
				if ii := i + k; ii >= 0 && ii < setN {
					sum += w[k+2] * s.set[j*setN+ii]
					ws += w[k+2]
				}
			}
			s.tmp[j*setN+i] = sum / ws
		}
	}
	for j := 0; j < setN; j++ {
		for i := 0; i < setN; i++ {
			sum, ws := 0.0, 0.0
			for k := -2; k <= 2; k++ {
				if jj := j + k; jj >= 0 && jj < setN {
					sum += w[k+2] * s.tmp[jj*setN+i]
					ws += w[k+2]
				}
			}
			s.blur[j*setN+i] = sum / ws
		}
	}
}

// latCoord splits a world coordinate into a lattice cell index relative to
// origin o (a multiple of step) and the fraction inside the cell. step is a
// power of two and the cell index is absolute, so the result is bit-identical
// whichever chunk asks (no chunk-dependent rounding).
func latCoord(v, o, step float64, n int) (int, float64) {
	f := v / step
	fl := math.Floor(f)
	i := int(int64(fl) - int64(o/step))
	t := f - fl
	if i < 0 {
		return 0, 0
	}
	if i > n-2 {
		return n - 2, 1
	}
	return i, t
}

// siteAt interpolates the habitat at world (x, z).
func (s *scratch) siteAt(x0, z0, x, z float64) site {
	i, tx := latCoord(x, x0-latMargin, latStep, latN)
	j, tz := latCoord(z, z0-latMargin, latStep, latN)
	a, b := &s.lat[j*latN+i], &s.lat[j*latN+i+1]
	c, d := &s.lat[(j+1)*latN+i], &s.lat[(j+1)*latN+i+1]
	w00, w10, w01, w11 := (1-tx)*(1-tz), tx*(1-tz), (1-tx)*tz, tx*tz
	var st site
	st.h = w00*a.h + w10*b.h + w01*c.h + w11*d.h
	st.moist = w00*a.moist + w10*b.moist + w01*c.moist + w11*d.moist
	st.ch = w00*a.ch + w10*b.ch + w01*c.ch + w11*d.ch
	st.dry = w00*a.dry + w10*b.dry + w01*c.dry + w11*d.dry
	st.cover = w00*a.cover + w10*b.cover + w01*c.cover + w11*d.cover
	st.a, st.b, st.c, st.d = a, b, c, d
	st.sPatch = s.sPatch
	st.w00, st.w10, st.w01, st.w11 = w00, w10, w01, w11
	st.gx = ((b.h-a.h)*(1-tz) + (d.h-c.h)*tz) / latStep
	st.gz = ((c.h-a.h)*(1-tx) + (d.h-b.h)*tx) / latStep
	return st
}

// edgeAt interpolates the blurred settlement factor (1 without settlement).
func (g *Generator) edgeAt(s *scratch, x0, z0, x, z float64) float64 {
	if g.factor == nil {
		return 1
	}
	i, tx := latCoord(x, x0-setMargin, setStep, setN)
	j, tz := latCoord(z, z0-setMargin, setStep, setN)
	b := &s.blur
	return (1-tz)*((1-tx)*b[j*setN+i]+tx*b[j*setN+i+1]) + tz*((1-tx)*b[(j+1)*setN+i]+tx*b[(j+1)*setN+i+1])
}

func (g *Generator) factorAt(x, z float64) float64 {
	if g.factor == nil {
		return 1
	}
	return clamp01(g.factor(x, z))
}

// layerGrid sizes the candidate grid of layer l to cover the chunk plus the
// conflict radius (in whole cells) and fills jittered positions and hashes.
func (g *Generator) layerGrid(s *scratch, l Layer, x0, z0, cell, radius float64) *grid {
	gr := &s.grids[l]
	rc := int64(math.Ceil(radius / cell))
	gr.ix0 = int64(math.Floor(x0/cell)) - rc
	gr.iz0 = int64(math.Floor(z0/cell)) - rc
	ix1 := int64(math.Floor((x0+chunkM)/cell)) + rc
	iz1 := int64(math.Floor((z0+chunkM)/cell)) + rc
	gr.nx, gr.nz = int(ix1-gr.ix0+1), int(iz1-gr.iz0+1)
	gr.c = slices.Grow(gr.c[:0], gr.nx*gr.nz)[:gr.nx*gr.nz]
	sl := g.sLayer[l]
	for j := 0; j < gr.nz; j++ {
		for i := 0; i < gr.nx; i++ {
			ix, iz := gr.ix0+int64(i), gr.iz0+int64(j)
			h := hash2(sl, ix, iz)
			r := seed.New(h)
			gr.c[j*gr.nx+i] = cand{
				x:    (float64(ix) + r.Float64()) * cell,
				z:    (float64(iz) + r.Float64()) * cell,
				prio: h,
			}
		}
	}
	return gr
}

// tempAt is the temperature used for species suitability. Highland Crossing
// fits the cooler conifer and dwarf-shrub belts below its lower summits.
func (g *Generator) tempAt(st *site) float64 {
	t := env.TemperatureAt(g.cl.AnnualMeanC, max(st.h, 0))
	if g.crossing {
		t -= 11 * smoothstep(135, 355, st.h)
	}
	return t
}

// suitT is the suitability of species sp at temperature t (tempAt of the
// site) with effective moisture m and slope; the temperature is computed
// once per candidate instead of once per species.
func (g *Generator) suitT(sp *Species, t, m, slope float64) float64 {
	return bell(t, sp.TempC) * bell(m, sp.Moisture) * (1 - smoothstep(0.7*sp.SlopeMax, sp.SlopeMax, slope))
}

// inChunkAt reports whether candidate cd lies in the chunk with origin (x0, z0).
func inChunkAt(x0, z0 float64, cd *cand) bool {
	return cd.x >= x0 && cd.x < x0+chunkM && cd.z >= z0 && cd.z < z0+chunkM
}

// habitat terms shared by all layers.
type habitat struct {
	st       site
	slope    float64
	riparian float64 // 0..1 stream banks and shores
	wetEdge  float64 // 0..1 very wet margins (reeds)
	moist    float64
	cover    float64 // forest stand cover 0..1
}

// rooting returns the fraction of a Highland Crossing site with soil
// deep enough to establish plants. Exposed rock thins every layer.
func (hb *habitat) rooting() float64 {
	return (1 - 0.94*smoothstep(0.16, 0.7, hb.slope)) * (1 - 0.55*smoothstep(120, 320, hb.st.h))
}

// habitatOf derives the habitat terms from an interpolated site (callers
// test the cheap site-only rejections first; habitat has no side effects).
func (g *Generator) habitatOf(st site) habitat {
	var hb habitat
	hb.st = st
	hb.slope = math.Hypot(st.gx, st.gz)
	shore := 1 - smoothstep(0.3, 5, st.dry)
	hb.riparian = max(smoothstep(0.02, 0.25, st.ch), shore)
	hb.wetEdge = max(smoothstep(0.05, 0.3, st.ch)*(1-smoothstep(0.5, 0.8, st.ch)), 1-smoothstep(0.1, 1.5, st.dry))
	hb.moist = clamp01(st.moist + 0.3*hb.riparian)
	cover := smoothstep(g.theta-0.15, g.theta+0.15, st.cover)
	hb.cover = max(cover, 0.85*smoothstep(0.02, 0.25, st.ch)) // riparian strips along streams
	return hb
}

func (g *Generator) treeCandidate(x0, z0 float64, s *scratch, cd *cand) {
	if g.density <= 0 {
		return
	}
	// Site-only rejections first (habitatOf has no side effects, so the
	// order of rejections does not change the result).
	site := s.siteAt(x0, z0, cd.x, cd.z)
	if site.dry < 0.6 || site.ch > 0.35 {
		return // under water, shoreline or stream bed
	}
	treeLine := 1 - smoothstep(g.treeLine-g.lineFade, g.treeLine, site.h)
	if treeLine <= 0 {
		return
	}
	hb := g.habitatOf(site)
	st := &hb.st
	t := g.tempAt(st)
	r := seed.New(cd.prio ^ 0x5bd1e995)
	uExist, uSpecies := r.Float64(), r.Float64()
	// Existence depends on the best suitability only, so it is decided
	// before the species weights (patch noise, exp): every test is free of
	// side effects and the candidate is placed under exactly the same
	// conditions as when the weights came first (weights are positive
	// wherever suitability is, so sum > 0 implies best > 0).
	var su [numSpecies]float64
	best := 0.0
	for k := Oak; k <= Palm; k++ {
		su[k] = g.suitT(&g.species[k], t, hb.moist, hb.slope)
		if su[k] > 0 {
			best = max(best, su[k])
		}
	}
	if best <= 0 {
		return
	}
	stand := 0.04 + 0.96*hb.cover*math.Sqrt(hb.cover)
	if g.crossing {
		// Isolated trees persist in glades. Exposed slopes thin earlier
		// than the hard slope limit of a species.
		stand *= (0.18 + 0.82*hb.cover) * hb.rooting()
	}
	p := min(1, 1.6*math.Sqrt(g.density)*math.Sqrt(best)) * stand * treeLine * (0.25 + 0.75*g.edgeAt(s, x0, z0, cd.x, cd.z))
	if uExist >= p {
		return
	}
	// Exact settlement clearance around the trunk (roads, driveways, pads).
	if g.factor != nil {
		f := g.factorAt(cd.x, cd.z)
		if f <= 0 || uExist >= p*f {
			return
		}
		for _, o := range [4][2]float64{{treeClearM, 0}, {-treeClearM, 0}, {0, treeClearM}, {0, -treeClearM}} {
			if g.factorAt(cd.x+o[0], cd.z+o[1]) <= 0 {
				return
			}
		}
	}
	// Species weights (stand composition): suitability x abundance x
	// low-frequency patches (one species dominating a stand) x riparian
	// affinity; birch as a pioneer prefers open ground and edges.
	var w [numSpecies]float64
	sum := 0.0
	for k := Oak; k <= Palm; k++ {
		if su[k] <= 0 {
			continue
		}
		sp := &g.species[k]
		wk := su[k] * sp.Abundance * math.Exp(1.6*st.patchAt(k)) * (1 + 3*hb.riparian*sp.Riparian)
		if k == Birch {
			wk *= 1 + 1.5*(1-hb.cover)
		}
		w[k] = wk
		sum += wk
	}
	if sum <= 0 {
		return
	}
	k := pickSpecies(&w, sum, uSpecies, Oak, Palm)
	in, q := inChunkAt(x0, z0, cd), 0.0
	if in {
		q = g.suitT(&g.species[k], t, hb.moist, hb.slope) * (0.5 + 0.5*treeLine)
	}
	g.finish(cd, k, &r, in, q, 0)
}

func (g *Generator) shrubCandidate(x0, z0 float64, s *scratch, cd *cand, trees *grid) {
	if g.density <= 0 {
		return
	}
	site := s.siteAt(x0, z0, cd.x, cd.z)
	if site.dry < 0.4 || site.ch > 0.4 {
		return
	}
	alpine := 1 - smoothstep(g.shrubLine-g.lineFade, g.shrubLine, site.h)
	if alpine <= 0 {
		return
	}
	hb := g.habitatOf(site)
	st := &hb.st
	t := g.tempAt(st)
	r := seed.New(cd.prio ^ 0x5bd1e995)
	uExist, uSpecies := r.Float64(), r.Float64()
	// As for trees: existence first, species weights only for survivors.
	var su [numSpecies]float64
	best := 0.0
	for k := Hazel; k <= TropicalShrub; k++ {
		su[k] = g.suitT(&g.species[k], t, hb.moist, hb.slope)
		if su[k] > 0 {
			best = max(best, su[k])
		}
	}
	if best <= 0 {
		return
	}
	// Shrubs concentrate at forest edges and in glades, thin under dense canopy;
	// above the tree line they replace trees (krummholz, dwarf shrubs).
	edgeness := 4 * hb.cover * (1 - hb.cover)
	aboveTL := smoothstep(g.treeLine-g.lineFade, g.treeLine, st.h)
	dens := 0.06 + 0.45*edgeness + 0.1*(1-hb.cover) + 0.35*aboveTL
	if g.crossing {
		dens *= (1 - 0.78*aboveTL) * hb.rooting()
	}
	p := g.density * dens * best * alpine * (0.25 + 0.75*g.edgeAt(s, x0, z0, cd.x, cd.z))
	if uExist >= p || g.nearExisting(trees, treeCell, cd.x, cd.z, shrubTrunkM) {
		return
	}
	if g.factor != nil {
		if f := g.factorAt(cd.x, cd.z); f <= 0 || uExist >= p*f {
			return
		}
	}
	var w [numSpecies]float64
	sum := 0.0
	for k := Hazel; k <= TropicalShrub; k++ {
		if su[k] <= 0 {
			continue
		}
		w[k] = su[k] * g.species[k].Abundance * math.Exp(1.2*st.patchAt(k))
		sum += w[k]
	}
	if sum <= 0 {
		return
	}
	k := pickSpecies(&w, sum, uSpecies, Hazel, TropicalShrub)
	in, q := inChunkAt(x0, z0, cd), 0.0
	if in {
		q = g.suitT(&g.species[k], t, hb.moist, hb.slope)
	}
	g.finish(cd, k, &r, in, q, 0.4*rankOf(cd.prio))
}

func (g *Generator) groundCandidate(x0, z0 float64, s *scratch, cd *cand, trees, shrubs *grid) {
	if g.density <= 0 {
		return
	}
	site := s.siteAt(x0, z0, cd.x, cd.z)
	if site.dry < 0.05 || site.ch > 0.6 {
		return
	}
	alpine := 1 - smoothstep(g.plantLine-g.lineFade, g.plantLine, site.h)
	if alpine <= 0 {
		return
	}
	hb := g.habitatOf(site)
	if g.crossing {
		alpine *= hb.rooting()
	}
	st := &hb.st
	t := g.tempAt(st)
	r := seed.New(cd.prio ^ 0x5bd1e995)
	uExist, uSpecies := r.Float64(), r.Float64()
	dryLand := smoothstep(0.3, 1.0, st.dry) * (1 - smoothstep(0.2, 0.35, st.ch))
	var w [numSpecies]float64
	w[MeadowGrass] = g.suitT(&g.species[MeadowGrass], t, hb.moist, hb.slope) * 0.6 * (1 - 0.8*hb.cover) * dryLand
	if fern := g.suitT(&g.species[Fern], t, hb.moist, hb.slope) * 0.45 * hb.cover * dryLand; fern > 0 {
		w[Fern] = fern * smoothstep(-0.1, 0.4, st.patchAt(Fern)) // patchy (noise only where ferns can grow)
	}
	w[Reed] = g.suitT(&g.species[Reed], t, hb.moist, hb.slope) * 0.9 * hb.wetEdge
	sum := w[MeadowGrass] + w[Fern] + w[Reed]
	if sum <= 0 {
		return
	}
	p := g.density * min(1, sum) * alpine * (0.25 + 0.75*g.edgeAt(s, x0, z0, cd.x, cd.z))
	if uExist >= p || g.nearExisting(trees, treeCell, cd.x, cd.z, groundTrunkM) || g.nearExisting(shrubs, shrubCell, cd.x, cd.z, groundTrunkM) {
		return
	}
	if g.factor != nil {
		if f := g.factorAt(cd.x, cd.z); f <= 0 || uExist >= p*f {
			return
		}
	}
	k := pickSpecies(&w, sum, uSpecies, MeadowGrass, Reed)
	in, q := inChunkAt(x0, z0, cd), 0.0
	if in {
		q = g.suitT(&g.species[k], t, hb.moist, hb.slope)
	}
	g.finish(cd, k, &r, in, q, rankOf(cd.prio))
}

func pickSpecies(w *[numSpecies]float64, sum, u float64, first, last uint16) uint16 {
	pick := u * sum
	k := first
	for ; k < last; k++ {
		if pick < w[k] {
			break
		}
		pick -= w[k]
	}
	for w[k] == 0 && k > first {
		k--
	}
	return k
}

// rankOf is the LOD rank of a candidate in [0, 1), from its own hash bits
// (independent of the other draws, so ground plants can be rejected by rank
// before any habitat evaluation).
func rankOf(prio uint64) float32 {
	return float32(seed.Mix64(prio^0x2545f4914f6cdd1d)>>40) * (1.0 / (1 << 24))
}

// finish marks cd as existing with species k, draws yaw and scale and sets
// the LOD rank (0 for trees; shrubs use 0.4x their rank so they survive
// coarser LODs than ground plants). Candidates outside the chunk (in is
// false) exist only to suppress or block in-chunk ones (existence,
// species, position) and are never emitted, so their yaw and scale draws
// are skipped (r is not used afterwards) and callers need not compute
// their quality.
func (g *Generator) finish(cd *cand, k uint16, r *seed.Rand, in bool, quality float64, rank float32) {
	cd.exists = true
	cd.species = k
	cd.rank = rank
	if !in {
		return
	}
	sp := &g.species[k]
	cd.yaw = float32(r.Float64() * 2 * math.Pi)
	sc := math.Exp(sp.ScaleSigma*r.Norm()) * (0.7 + 0.3*clamp01(quality))
	cd.scale = float32(max(sp.Scale[0], min(sp.Scale[1], sc)))
}

// nearExisting reports whether an existing candidate of grid gr lies within d of (x, z).
func (g *Generator) nearExisting(gr *grid, cell, x, z, d float64) bool {
	ix0, ix1 := int64(math.Floor((x-d)/cell)), int64(math.Floor((x+d)/cell))
	iz0, iz1 := int64(math.Floor((z-d)/cell)), int64(math.Floor((z+d)/cell))
	for iz := iz0; iz <= iz1; iz++ {
		for ix := ix0; ix <= ix1; ix++ {
			if o := gr.at(ix, iz); o != nil && o.exists {
				if dx, dz := o.x-x, o.z-z; dx*dx+dz*dz < d*d {
					return true
				}
			}
		}
	}
	return false
}

// suppress applies the spacing rule to the candidates selected by want: a
// candidate is removed when an existing neighbour with higher priority lies
// closer than the mean spacing of both species. Decisions only read the
// "exists" state computed before this pass (kept in a second flag), so the
// result does not depend on iteration order.
func (g *Generator) suppress(gr *grid, cell, radius float64, want func(*cand) bool) {
	rc := int(math.Ceil(radius / cell))
	// Mark losers first (reading only the pre-pass existence), then clear.
	for j := 0; j < gr.nz; j++ {
		for i := 0; i < gr.nx; i++ {
			cd := &gr.c[j*gr.nx+i]
			if !cd.exists || !want(cd) {
				continue
			}
			spA := g.species[cd.species].SpacingM
		scan:
			for dj := -rc; dj <= rc; dj++ {
				for di := -rc; di <= rc; di++ {
					ii, jj := i+di, j+dj
					if (di == 0 && dj == 0) || ii < 0 || jj < 0 || ii >= gr.nx || jj >= gr.nz {
						continue
					}
					o := &gr.c[jj*gr.nx+ii]
					if !o.exists || !wins(o, cd) {
						continue
					}
					d := 0.5 * (spA + g.species[o.species].SpacingM)
					if dx, dz := o.x-cd.x, o.z-cd.z; dx*dx+dz*dz < d*d {
						cd.rank = -1 // loser mark (rank is re-drawn only for existing plants)
						break scan
					}
				}
			}
		}
	}
	for k := range gr.c {
		if gr.c[k].exists && gr.c[k].rank < 0 {
			gr.c[k].exists = false
		}
	}
}

// wins orders candidates by priority (ties by position, practically never).
func wins(a, b *cand) bool {
	if a.prio != b.prio {
		return a.prio > b.prio
	}
	if a.x != b.x {
		return a.x > b.x
	}
	return a.z > b.z
}
