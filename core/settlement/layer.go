// Package settlement plugs the settlement planner (core/settle), the
// material table (core/material) and the structural solver
// (core/structure) into the engine as its sim.Settlement layer.
//
// It contributes the graded terrain and surface classes (terrain.Modifier),
// the BUILDINGS, MESH (road furniture), PROPS, POINTS and DEBRIS sections of
// every chunk, and it owns the persistent state of buildings and free
// objects: component damage and detachment (solved to a fixed point by
// core/structure), settled debris poses, and moved, spawned and removed
// props. That state is kept as sparse per-chunk deltas against the
// generated world (format in delta.go); chunk content is always
// "regenerate, then apply deltas", so a chunk reloaded from a save is
// byte-identical to the chunk before the save.
//
// Concurrency: FillChunk and ModifyTerrain run on generation workers;
// ApplyEvent, ResetChunks, Flush and Info on the engine goroutine. Mutable
// state is guarded by one RWMutex.
package settlement

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"math"
	"slices"
	"sync"
	"sync/atomic"

	"ultrareal/core/material"
	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/structure"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// Layer is the settlement layer of one world. Create it with New.
type Layer struct {
	cfg     world.Config
	plan    *settle.Plan // nil: the world has no settlement (props only)
	kinds   []settle.PropKind
	store   sim.LayerStore
	corrupt func(world.ChunkCoord, error)

	genIdx map[world.EntityID]int32 // generated prop id -> index in plan.Props()
	bldIdx map[world.EntityID]int   // building id -> index in plan.Buildings()
	cache  []bcache                 // per building, wire components (lazy)
	meshes sync.Map                 // world.ChunkCoord -> []proto.Mesh (road furniture, immutable)

	ver   atomic.Uint64 // bumped on every change of building state (StructureVersion)
	mu    sync.RWMutex
	blds  map[world.EntityID]*bstate          // buildings with structural state
	gone  map[world.EntityID]struct{}         // generated props no longer at their origin
	props map[world.ChunkCoord][]propEntry    // props with a delta, by owning chunk, sorted by id
	owner map[world.EntityID]world.ChunkCoord // chunk holding each prop entry
	dirty map[world.ChunkCoord]struct{}       // chunks whose stored delta is stale

	// legacyGen is the generation whose component indices the stored deltas
	// use (sim.WorldContext.SettlementIndexGen), 0 = current.
	legacyGen uint32
	// repaired counts detached components of legacy records that load gave
	// a quiet in-flight record (repairLegacyDebris; WorldInfo).
	repaired int

	// Engine goroutine only.
	sv     structure.Solver
	before []structure.Status
}

// bstate is the mutable structural state of one building.
type bstate struct {
	b      *settle.Building
	model  *structure.Model // full model (exterior + interior), like detail 1
	st     *structure.State
	debris map[uint32]pose   // settled poses of detached components
	moving map[uint32]moving // detached components in flight (DebrisMoving); never also in debris
	open   map[uint32]bool   // doors left open (DoorState)
}

func newBState(b *settle.Building, m *structure.Model) *bstate {
	return &bstate{b: b, model: m, st: m.NewState(), debris: map[uint32]pose{}, moving: map[uint32]moving{}, open: map[uint32]bool{}}
}

// bcache holds a building's wire components in their generated state.
type bcache struct {
	once                sync.Once
	head, all           []proto.Component
	headLinks, allLinks [][2]uint32
}

// HasSettlement reports whether a world with cfg gets a planned
// neighbourhood (worlds with zero urban and building density, such as the
// forest preset, have none; they still get the layer for player-placed
// props).
func HasSettlement(cfg world.Config) bool { return cfg.UrbanDensity > 0 || cfg.BuildingDensity > 0 }

// New is the sim.SettlementFactory: it plans the settlement (on the
// generator's natural heights and water mask) and loads the stored deltas.
// Deltas that cannot be decoded or do not match the plan are reported
// through w.Corrupt and skipped.
func New(ctx context.Context, w sim.WorldContext) (sim.Settlement, error) {
	l, err := newLayer(ctx, w)
	if err != nil {
		return nil, err
	}
	return l, nil
}

func newLayer(ctx context.Context, w sim.WorldContext) (*Layer, error) {
	var plan *settle.Plan
	if HasSettlement(w.Config) && w.Terrain != nil {
		g := w.Terrain
		var gerr error
		base := func(x, z float64) float64 {
			h, err := g.Height(ctx, x, z)
			if err != nil && gerr == nil {
				gerr = err
			}
			return h
		}
		water := func(x, z float64) bool {
			wet, err := g.IsWater(ctx, x, z)
			if err != nil && gerr == nil {
				gerr = err
			}
			return wet
		}
		plan = settle.NewPlan(w.Config, base, settle.WithWater(water))
		if gerr != nil {
			return nil, fmt.Errorf("settlement plan: %w", gerr)
		}
	}
	return layerWithPlan(w, plan)
}

func layerWithPlan(w sim.WorldContext, plan *settle.Plan) (*Layer, error) {
	l := &Layer{plan: plan, cfg: w.Config, kinds: settle.PropKinds(), store: w.Store, corrupt: w.Corrupt, legacyGen: w.SettlementIndexGen,
		genIdx: map[world.EntityID]int32{}, bldIdx: map[world.EntityID]int{},
		blds: map[world.EntityID]*bstate{}, gone: map[world.EntityID]struct{}{},
		props: map[world.ChunkCoord][]propEntry{}, owner: map[world.EntityID]world.ChunkCoord{},
		dirty: map[world.ChunkCoord]struct{}{}}
	if l.corrupt == nil {
		l.corrupt = func(world.ChunkCoord, error) {}
	}
	if plan != nil {
		for i, p := range l.plan.Props() {
			l.genIdx[p.ID] = int32(i)
		}
		for i, b := range l.plan.Buildings() {
			l.bldIdx[b.ID] = i
		}
		l.cache = make([]bcache, len(l.plan.Buildings()))
	}
	if l.store != nil {
		if err := l.load(); err != nil {
			return nil, err
		}
	}
	return l, nil
}

// Plan returns the settlement plan (nil if the world has none).
func (l *Layer) Plan() *settle.Plan { return l.plan }

// ModifyTerrain implements terrain.Modifier: graded heights (pads,
// driveways, road beds, kerbs) and surface classes, batched per tile.
func (l *Layer) ModifyTerrain(g terrain.Grid, heights []float64, surface []uint8) {
	if l.plan != nil {
		l.plan.ModifyGrid(g.X0, g.Z0, g.Step, g.N, heights, surface)
	}
}

// VegetationFactor is the vegetation density factor at (x, z) (0 where the
// settlement cleared the ground); see sim.WorldContext.VegetationMask.
func (l *Layer) VegetationFactor(x, z float64) float64 {
	if l.plan == nil {
		return 1
	}
	return l.plan.VegetationFactor(x, z)
}

// Info implements sim.Settlement: materials, prop kinds, the settlement
// summary and, when there is a neighbourhood, a spawn point on a sidewalk
// of the street nearest its centre.
func (l *Layer) Info(info map[string]any) {
	info["materials"] = material.Table()
	info["prop_kinds"] = l.kinds
	l.mu.RLock()
	if l.repaired > 0 {
		info["debris_repaired"] = l.repaired
	}
	l.mu.RUnlock()
	if l.plan == nil || len(l.plan.Roads()) == 0 {
		return
	}
	s := l.plan.Summary()
	info["settlement"] = s
	info["spawn"] = s.Spawn
}

// StructureVersion changes whenever the state of any building changes
// (events, resets); population uses it to re-check homes.
func (l *Layer) StructureVersion() uint64 { return l.ver.Load() }

// BuildingIntegrity returns the share, by mass, of a building's
// above-ground exterior and structural components (protocol head without
// foundations) that are still in place (intact or damaged): 1 for an
// untouched or unknown building, 0 when everything above the foundations
// has collapsed or been destroyed.
func (l *Layer) BuildingIntegrity(id world.EntityID) float64 {
	l.mu.RLock()
	defer l.mu.RUnlock()
	bs := l.blds[id]
	if bs == nil {
		return 1
	}
	var standing, total float64
	for i := range bs.b.Components {
		c := &bs.b.Components[i]
		if c.Kind == settle.KindFoundation {
			continue
		}
		total += c.Mass
		if bs.st.Status[i].Alive() {
			standing += c.Mass
		}
	}
	if total <= 0 {
		return 1
	}
	return standing / total
}

// building returns the plan's building with id, or nil.
func (l *Layer) building(id world.EntityID) (*settle.Building, int) {
	if l.plan == nil {
		return nil, -1
	}
	i, ok := l.bldIdx[id]
	if !ok {
		return nil, -1
	}
	return l.plan.Buildings()[i], i
}

// isDoor reports whether component k of building i exists and is a door.
func (l *Layer) isDoor(i int, k uint32) bool {
	all := l.wire(i).all
	return int(k) < len(all) && all[k].Kind == uint8(settle.KindDoor)
}

// wire returns the cached wire components of building i.
func (l *Layer) wire(i int) *bcache {
	c := &l.cache[i]
	c.once.Do(func() {
		b := l.plan.Buildings()[i]
		all, links := b.AllComponents(true)
		c.all = make([]proto.Component, len(all))
		for k := range all {
			c.all[k] = wireComponent(&all[k])
		}
		c.head = c.all[:len(b.Components)]
		for _, lk := range links {
			c.allLinks = append(c.allLinks, [2]uint32{lk.A, lk.B})
		}
		for _, lk := range b.Links {
			c.headLinks = append(c.headLinks, [2]uint32{lk.A, lk.B})
		}
	})
	return c
}

func wireComponent(c *settle.Component) proto.Component {
	return proto.Component{Kind: uint8(c.Kind), Material: uint8(c.Material), State: 0, Flags: c.Flags,
		Pos:  [3]float32{float32(c.Pos[0]), float32(c.Pos[1]), float32(c.Pos[2])},
		Yaw:  float32(c.Yaw),
		Size: [3]float32{float32(c.Size[0]), float32(c.Size[1]), float32(c.Size[2])}, Health: 1, MassKg: float32(c.Mass)}
}

// stateFor returns the structural state of building b, creating it.
// l.mu must be held for writing.
func (l *Layer) stateFor(b *settle.Building) (*bstate, error) {
	if bs := l.blds[b.ID]; bs != nil {
		return bs, nil
	}
	m, err := b.StructureModel(true, l.cfg.Gravity)
	if err != nil {
		return nil, fmt.Errorf("structure model of building %#x: %w", uint64(b.ID), err)
	}
	bs := newBState(b, m)
	l.blds[b.ID] = bs
	return bs, nil
}

// trivial reports whether bs equals the generated (intact) building.
func (bs *bstate) trivial() bool {
	if len(bs.debris) > 0 || len(bs.moving) > 0 || len(bs.open) > 0 {
		return false
	}
	for i, s := range bs.st.Status {
		if s != structure.Intact || bs.st.Damage[i] != 0 {
			return false
		}
	}
	return true
}

// ---------------------------------------------------------------- persistence

// load reads every stored chunk delta, in chunk order.
func (l *Layer) load() error {
	cs, err := l.store.Chunks()
	if err != nil {
		return fmt.Errorf("list settlement deltas: %w", err)
	}
	slices.SortFunc(cs, cmpChunk)
	for _, c := range cs {
		b, ok, err := l.store.Get(c)
		if err != nil {
			l.corrupt(c, err)
			continue
		}
		if !ok {
			continue
		}
		rec, err := decodeRec(b)
		remapped := false
		if err == nil && l.legacyGen != 0 {
			remapped, err = l.remapLegacy(&rec)
		}
		if err == nil {
			err = l.applyRec(c, rec)
		}
		if err != nil {
			l.corrupt(c, err)
			continue
		}
		if remapped {
			l.dirty[c] = struct{}{} // written back in this core's layout at the next commit
		}
	}
	return nil
}

// remapLegacy rewrites the component indices of rec from the layout of
// generation l.legacyGen to this core's (see settle.Building.LegacyStarts):
// the state of a ceiling or roof that is now cut into sections goes to
// every section, its settled debris pose is dropped (the sections are
// detached without a pose: they fall again), other indices shift. It
// reports whether anything changed.
func (l *Layer) remapLegacy(rec *chunkRec) (bool, error) {
	if l.legacyGen != 3 {
		return false, fmt.Errorf("%w: no component index mapping from gen_version %d", errMismatch, l.legacyGen)
	}
	changed := false
	for bi := range rec.buildings {
		br := &rec.buildings[bi]
		b, _ := l.building(br.id)
		if b == nil {
			return false, fmt.Errorf("%w: building %#x", errMismatch, uint64(br.id))
		}
		starts := b.LegacyStarts()
		old := len(starts) - 1
		at := func(o uint32) (int32, int32, error) {
			if int(o) >= old {
				return 0, 0, fmt.Errorf("%w: building %#x has no gen_version 3 component %d", errMismatch, uint64(br.id), o)
			}
			return starts[o], starts[o+1], nil
		}
		var comps []compState
		for _, cs := range br.comps {
			s, e, err := at(cs.index)
			if err != nil {
				return false, err
			}
			for k := s; k < e; k++ {
				comps = append(comps, compState{index: uint32(k), status: cs.status, damage: cs.damage})
			}
			changed = changed || s != int32(cs.index) || e-s != 1
		}
		var debris []debrisRec
		for _, d := range br.debris {
			s, e, err := at(d.index)
			if err != nil {
				return false, err
			}
			changed = changed || s != int32(d.index) || e-s != 1
			if e-s == 1 {
				debris = append(debris, debrisRec{index: uint32(s), pose: d.pose})
			}
		}
		var flying []movingRec
		for _, m := range br.moving {
			s, e, err := at(m.index)
			if err != nil {
				return false, err
			}
			changed = changed || s != int32(m.index) || e-s != 1
			if e-s == 1 {
				flying = append(flying, movingRec{index: uint32(s), moving: m.moving})
			}
		}
		br.moving = flying
		open := br.open[:0:0]
		for _, k := range br.open {
			s, _, err := at(k)
			if err != nil {
				return false, err
			}
			changed = changed || s != int32(k)
			open = append(open, uint32(s))
		}
		br.comps, br.debris, br.open = comps, debris, open
	}
	return changed, nil
}

var errMismatch = errors.New("settlement: stored delta does not match the generated world")

// applyRec validates a decoded chunk delta against the plan and installs
// it; on error nothing is installed.
func (l *Layer) applyRec(c world.ChunkCoord, rec chunkRec) error {
	type pending struct {
		bs  *bstate
		rec buildingRec
	}
	var bps []pending
	for _, br := range rec.buildings {
		b, _ := l.building(br.id)
		if b == nil || world.ChunkOf(b.Origin[0], b.Origin[2]) != c {
			return fmt.Errorf("%w: building %#x not in chunk %v", errMismatch, uint64(br.id), c)
		}
		m, err := b.StructureModel(true, l.cfg.Gravity)
		if err != nil {
			return err
		}
		for _, cs := range br.comps {
			if int(cs.index) >= m.Len() {
				return fmt.Errorf("%w: building %#x has no component %d", errMismatch, uint64(br.id), cs.index)
			}
		}
		for _, d := range br.debris {
			if int(d.index) >= m.Len() {
				return fmt.Errorf("%w: building %#x has no component %d", errMismatch, uint64(br.id), d.index)
			}
		}
		for _, mv := range br.moving {
			if !storedDetached(br, mv.index) {
				return fmt.Errorf("%w: building %#x component %d in flight but not detached", errMismatch, uint64(br.id), mv.index)
			}
			if _, settled := slices.BinarySearchFunc(br.debris, mv.index, func(d debrisRec, k uint32) int { return cmp.Compare(d.index, k) }); settled {
				return fmt.Errorf("%w: building %#x component %d both settled and in flight", errMismatch, uint64(br.id), mv.index)
			}
		}
		for _, k := range br.open {
			if !l.isDoor(l.bldIdx[b.ID], k) {
				return fmt.Errorf("%w: building %#x component %d is not a door", errMismatch, uint64(br.id), k)
			}
		}
		bps = append(bps, pending{newBState(b, m), br})
	}
	for _, id := range rec.gone {
		gi, ok := l.genIdx[id]
		if !ok || l.originOf(gi) != c {
			return fmt.Errorf("%w: prop %#x was not generated in chunk %v", errMismatch, uint64(id), c)
		}
	}
	for _, p := range rec.props {
		if world.ChunkOf(p.Pos[0], p.Pos[2]) != c || int(p.Kind) >= len(l.kinds) {
			return fmt.Errorf("%w: prop %#x", errMismatch, uint64(p.ID))
		}
		if _, dup := l.owner[p.ID]; dup {
			return fmt.Errorf("%w: prop %#x stored twice", errMismatch, uint64(p.ID))
		}
		if gi, gen := l.genIdx[p.ID]; gen {
			if g := l.plan.Props()[gi]; g.Kind != p.Kind {
				return fmt.Errorf("%w: prop %#x kind %d, generated %d", errMismatch, uint64(p.ID), p.Kind, g.Kind)
			}
		} else if p.ID&world.RuntimeIDBit == 0 {
			return fmt.Errorf("%w: prop %#x is neither generated nor runtime", errMismatch, uint64(p.ID))
		}
	}
	// Install.
	for _, bp := range bps {
		for _, cs := range bp.rec.comps {
			bp.bs.st.Status[cs.index] = structure.Status(cs.status)
			bp.bs.st.Damage[cs.index] = cs.damage
		}
		for _, d := range bp.rec.debris {
			bp.bs.debris[d.index] = d.pose
		}
		for _, k := range bp.rec.open {
			bp.bs.open[k] = true
		}
		for _, mv := range bp.rec.moving {
			bp.bs.moving[mv.index] = mv.moving
		}
		if rec.legacy() {
			l.repaired += l.repairLegacyDebris(bp.bs)
		}
		l.blds[bp.bs.b.ID] = bp.bs
	}
	for _, id := range rec.gone {
		l.gone[id] = struct{}{}
	}
	if len(rec.props) > 0 {
		l.props[c] = rec.props
		for _, p := range rec.props {
			l.owner[p.ID] = c
			if _, gen := l.genIdx[p.ID]; gen {
				l.gone[p.ID] = struct{}{} // an entry elsewhere implies it left its origin
			}
		}
	}
	return nil
}

// storedDetached reports whether br stores component k as detached.
func storedDetached(br buildingRec, k uint32) bool {
	i, ok := slices.BinarySearchFunc(br.comps, k, func(c compState, k uint32) int { return cmp.Compare(c.index, k) })
	return ok && structure.Status(br.comps[i].status) == structure.Detached
}

// repairLegacyDebris gives every detached component of bs that has neither
// a settled pose nor an in-flight record - in a record written before
// in-flight debris existed (format 1 or 2): a piece that was moving (or
// waiting to fall) when the save was taken - a quiet in-flight record at
// its built pose with no velocity. The client drops it from there; its
// contacts do not damage buildings (proto.MovingQuiet), so the repaired
// world keeps the stored component states instead of replaying the
// collapse. It returns the number of components repaired.
func (l *Layer) repairLegacyDebris(bs *bstate) int {
	n := 0
	all := l.wire(l.bldIdx[bs.b.ID]).all
	for k, s := range bs.st.Status {
		i := uint32(k)
		if s != structure.Detached || k >= len(all) {
			continue
		}
		if _, ok := bs.debris[i]; ok {
			continue
		}
		if _, ok := bs.moving[i]; ok {
			continue
		}
		bs.moving[i] = moving{pose: builtPose(bs.b, &all[k]), flags: proto.MovingQuiet}
		n++
	}
	return n
}

// builtPose is the world pose of component c of building b as generated
// (the inverse of toLocal: rotation about Y by the building's and the
// component's yaw).
func builtPose(b *settle.Building, c *proto.Component) pose {
	s, co := math.Sincos(b.Yaw)
	lx, ly, lz := float64(c.Pos[0]), float64(c.Pos[1]), float64(c.Pos[2])
	half := (b.Yaw + float64(c.Yaw)) / 2
	return pose{
		Pos: [3]float64{b.Origin[0] + lx*co + lz*s, b.Origin[1] + ly, b.Origin[2] - lx*s + lz*co},
		Rot: [4]float32{0, float32(math.Sin(half)), 0, float32(math.Cos(half))},
	}
}

// DebrisUnsettled reports whether any building has a detached component
// without a settled pose: debris that is (or may be) still moving on the
// client, whose current state only the client knows (sim.DebrisTracker).
func (l *Layer) DebrisUnsettled() bool {
	l.mu.RLock()
	defer l.mu.RUnlock()
	for _, bs := range l.blds {
		for k, s := range bs.st.Status {
			if s != structure.Detached {
				continue
			}
			if _, ok := bs.debris[uint32(k)]; !ok {
				return true
			}
		}
	}
	return false
}

// originOf returns the chunk a generated prop was generated in.
func (l *Layer) originOf(gi int32) world.ChunkCoord {
	p := l.plan.Props()[gi]
	return world.ChunkOf(p.Pos[0], p.Pos[2])
}

// recLocked assembles the stored delta of chunk c. l.mu must be held.
func (l *Layer) recLocked(c world.ChunkCoord) chunkRec {
	var rec chunkRec
	if l.plan != nil {
		for _, b := range l.plan.BuildingsIn(c) {
			bs := l.blds[b.ID]
			if bs == nil || bs.trivial() {
				continue
			}
			br := buildingRec{id: b.ID}
			for i, s := range bs.st.Status {
				if s != structure.Intact || bs.st.Damage[i] != 0 {
					br.comps = append(br.comps, compState{index: uint32(i), status: uint8(s), damage: bs.st.Damage[i]})
				}
			}
			for i, p := range bs.debris {
				br.debris = append(br.debris, debrisRec{index: i, pose: p})
			}
			slices.SortFunc(br.debris, func(a, b debrisRec) int { return cmp.Compare(a.index, b.index) })
			for i, m := range bs.moving {
				br.moving = append(br.moving, movingRec{index: i, moving: m})
			}
			slices.SortFunc(br.moving, func(a, b movingRec) int { return cmp.Compare(a.index, b.index) })
			for k := range bs.open {
				br.open = append(br.open, k)
			}
			slices.Sort(br.open)
			rec.buildings = append(rec.buildings, br)
		}
		slices.SortFunc(rec.buildings, func(a, b buildingRec) int { return cmp.Compare(a.id, b.id) })
		for _, p := range l.plan.PropsIn(c) {
			if _, ok := l.gone[p.ID]; ok {
				rec.gone = append(rec.gone, p.ID)
			}
		}
		slices.Sort(rec.gone)
	}
	rec.props = l.props[c]
	return rec
}

// Flush implements sim.Settlement: it writes the deltas of changed chunks
// to the layer store (an unchanged-from-generation chunk deletes its
// record).
func (l *Layer) Flush() error {
	type item struct {
		c world.ChunkCoord
		b []byte
	}
	l.mu.Lock()
	items := make([]item, 0, len(l.dirty))
	for c := range l.dirty {
		rec := l.recLocked(c)
		it := item{c: c}
		if !rec.empty() {
			it.b = rec.encode(nil)
		}
		items = append(items, it)
	}
	clear(l.dirty)
	l.mu.Unlock()
	slices.SortFunc(items, func(a, b item) int { return cmpChunk(a.c, b.c) })
	for i, it := range items {
		if err := l.store.Put(it.c, it.b); err != nil {
			l.mu.Lock()
			for _, rest := range items[i:] {
				l.dirty[rest.c] = struct{}{}
			}
			l.mu.Unlock()
			return fmt.Errorf("write settlement delta %v: %w", it.c, err)
		}
	}
	return nil
}

func cmpChunk(a, b world.ChunkCoord) int { return cmp.Or(cmp.Compare(a.X, b.X), cmp.Compare(a.Z, b.Z)) }
