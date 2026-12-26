package pop

import (
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strconv"
	"sync"
	"time"

	"ultrareal/core/env"
	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/world"
)

// Tier and push timing.
const (
	selectInterval = 0.5 // real seconds between active-set selections
	pushInterval   = 0.2 // real seconds between NpcBatch pushes (5 Hz)
	hysteresis     = 6.0 // m beyond the detail radius before an active person is dropped
	reselectMove   = 4.0 // m of viewer movement that forces a selection
	// Uninhabitable is the integrity (share of above-ground structure still
	// standing) below which residents leave their home.
	Uninhabitable = 0.7
)

// DefaultMaxActive is the default bound on individually simulated people
// (Config.MaxActiveNPCs = 0).
func DefaultMaxActive(cfg world.Config) int {
	if cfg.MaxActiveNPCs > 0 {
		return cfg.MaxActiveNPCs
	}
	if cfg.Preset == "small" {
		return 32
	}
	return 128
}

// StructureSource reports building condition (core/settlement implements it).
type StructureSource interface {
	// StructureVersion changes whenever any building's state changes.
	StructureVersion() uint64
	// BuildingIntegrity is the share (by mass) of the building's
	// above-ground exterior structure still in place: 1 when intact.
	BuildingIntegrity(id world.EntityID) float64
}

// Population is the population layer of one world (sim.Population): the
// closed-form Model plus the near tier around the viewer. Advance, Info,
// MarshalState and RestoreState run on the engine goroutine; Stats is safe
// for concurrent use.
type Population struct {
	m   *Model // nil: the world has no houses
	src StructureSource
	cap int

	epoch     uint32  // bumps when cached plans become stale
	trEpoch   uint32  // epoch the active people's transitions were checked at
	now       float64 // sim time of the current Advance
	structVer uint64
	planErrs  int

	// Plan cache: only people evaluated at the last selection (around the
	// viewer) and active people keep a cached day plan.
	pidx    []int32 // resident -> index in pc, -1
	pc      []*cachedPlan
	pcRes   []int32 // pc index -> resident
	pcFree  []*cachedPlan
	mark    []uint32 // resident -> selection generation that last evaluated it
	selGen  uint32
	scratch Plan
	idx     resIndex

	// editOff is the height change of the ground by terrain edits at a
	// world position (nil: none); outdoor people follow it.
	editOff func(x, z float64) float64

	slot     []int32 // resident -> index in active, -1
	active   []near
	next     []near
	cand     []cand
	grid     spatial
	selected bool
	selPos   [3]float64
	selR     float64
	selEpoch uint32
	inRadius int
	away     int

	sinceSelect, sincePush float64
	sentNonEmpty           bool
	nObstacles             int // obstacles passed to the last Advance

	idMsg    proto.NpcIdentity
	placeMsg proto.NpcPlace
	batch    proto.NpcBatch
	vehicles proto.VehicleBatch

	statsMu sync.Mutex
	stats   sim.PopulationStats
}

type cachedPlan struct {
	ok    bool
	day   int64
	epoch uint32
	plan  Plan
}

type cand struct {
	d   float64
	id  world.EntityID
	res int32
}

// New creates the population of model m (nil for a world without houses).
// src may be nil (buildings never change).
func New(m *Model, src StructureSource, maxActive int) *Population {
	p := &Population{m: m, src: src, cap: max(0, maxActive), structVer: math.MaxUint64}
	if m == nil {
		return p
	}
	n := m.census.Residents()
	p.slot = make([]int32, n)
	p.pidx = make([]int32, n)
	p.mark = make([]uint32, n)
	for i := range p.slot {
		p.slot[i], p.pidx[i] = -1, -1
	}
	p.idx = newResIndex(n)
	p.active = make([]near, 0, p.cap)
	p.next = make([]near, 0, p.cap)
	p.cand = make([]cand, 0, n)
	p.grid = newSpatial(p.cap)
	p.idMsg.People = make([]proto.NpcPerson, 0, p.cap)
	p.placeMsg.Places = make([]proto.NpcPlaceEntry, 0, p.cap)
	p.batch.Npcs = make([]proto.Npc, 0, p.cap)
	if m.cars != nil {
		p.vehicles.Vehicles = make([]proto.Vehicle, 0, len(m.cars.homes))
	}
	p.stats = sim.PopulationStats{Residents: n, Households: m.census.Households(), ActiveCap: p.cap}
	return p
}

// Factory is the sim.PopulationFactory: it builds the population on the
// world's settlement plan (none without one), following the environment's
// calendar and weather and the settlement's building state.
func Factory(ctx context.Context, w sim.WorldContext) (sim.Population, error) {
	cap := DefaultMaxActive(w.Config)
	planner, ok := w.Settlement.(interface{ Plan() *settle.Plan })
	if !ok || planner.Plan() == nil || len(planner.Plan().Buildings()) == 0 || w.Terrain == nil {
		return New(nil, nil, cap), nil
	}
	plan := planner.Plan()
	g := w.Terrain
	var gerr error
	ground := func(x, z float64) float64 {
		h, err := g.Height(ctx, x, z)
		if err != nil && gerr == nil {
			gerr = err
		}
		return plan.Height(x, z, h)
	}
	var sky Sky = FixedSky{Offset: env.StartDayOfYear*daySeconds + env.StartHour*3600}
	if em, ok := w.Environment.(*env.Model); ok {
		sky = EnvSky{M: em}
	}
	// Existing households, including any displaced by structural damage,
	// retain their homes when loading a save created before mixed land use.
	mixed := true
	if len(w.PopulationState) > 0 {
		var header struct {
			Mixed bool `json:"mixed_use"`
		}
		if err := json.Unmarshal(w.PopulationState, &header); err != nil {
			return nil, fmt.Errorf("population header: %w", err)
		}
		mixed = header.Mixed
	}
	m := newModel(w.Config, plan, ground, sky, mixed)
	if gerr != nil {
		return nil, fmt.Errorf("population ground: %w", gerr)
	}
	src, _ := w.Settlement.(StructureSource)
	p := New(m, src, cap)
	p.editOff = w.TerrainEditOffset
	return p, nil
}

// EnvSky adapts the environment model (calendar, precipitation).
type EnvSky struct{ M *env.Model }

// CalendarOffset implements Sky.
func (s EnvSky) CalendarOffset() float64 {
	d, _ := s.M.Calendar(0)
	return d * daySeconds
}

// Rain implements Sky.
func (s EnvSky) Rain(t float64) float64 {
	return math.Max(0, math.Min(1, s.M.WeatherAt(t).PrecipMMH/env.RainFullMMH))
}

// SunUp implements Sky (the y component of the unit sun direction).
func (s EnvSky) SunUp(t float64) float64 { return s.M.SunDirection(t)[1] }

// Model returns the closed-form model (nil without houses).
func (p *Population) Model() *Model { return p.m }

// EnvChanged implements sim.Population.
func (p *Population) EnvChanged() { p.epoch++; p.m.resetTraffic() }

// stateCached evaluates resident res at sim time t from its cached plan.
func (p *Population) stateCached(res int, t float64) (State, error) {
	cal := t + p.m.sky.CalendarOffset()
	day := dayOf(cal)
	k := p.pidx[res]
	if k < 0 {
		var c *cachedPlan
		if n := len(p.pcFree); n > 0 {
			c, p.pcFree = p.pcFree[n-1], p.pcFree[:n-1]
			c.ok = false
		} else {
			c = new(cachedPlan)
		}
		k = int32(len(p.pc))
		p.pidx[res] = k
		p.pc = append(p.pc, c)
		p.pcRes = append(p.pcRes, int32(res))
	}
	c := p.pc[k]
	if !c.ok || c.day != day || c.epoch != p.epoch {
		if err := p.m.planDay(res, day, &c.plan); err != nil {
			c.ok = false
			return State{}, err
		}
		c.ok, c.day, c.epoch = true, day, p.epoch
	}
	return p.m.stateIn(res, &c.plan, cal)
}

func (p *Population) planOf(res int) *Plan { return &p.pc[p.pidx[res]].plan }

// cachedOf returns resident res's cached plan or nil.
func (p *Population) cachedOf(res int) *cachedPlan {
	if k := p.pidx[res]; k >= 0 {
		return p.pc[k]
	}
	return nil
}

// evictPlans drops the cached plans of people neither evaluated by the
// last selection nor active.
func (p *Population) evictPlans() {
	for k := 0; k < len(p.pc); {
		r := p.pcRes[k]
		if p.mark[r] == p.selGen || p.slot[r] >= 0 {
			k++
			continue
		}
		p.pidx[r] = -1
		p.pcFree = append(p.pcFree, p.pc[k])
		last := len(p.pc) - 1
		if k != last {
			p.pc[k], p.pcRes[k] = p.pc[last], p.pcRes[last]
			p.pidx[p.pcRes[k]] = int32(k)
		}
		p.pc, p.pcRes = p.pc[:last], p.pcRes[:last]
	}
}

// Advance implements sim.Population.
func (p *Population) Advance(simTime, simDT, realDT float64, v sim.ViewerState, emit func(proto.Message)) bool {
	if p.m == nil {
		return false
	}
	start := time.Now()
	p.now = simTime
	changed := p.checkStructures(simTime + p.m.sky.CalendarOffset())
	if p.trEpoch != p.epoch {
		// Plans changed (clock jump, weather override, displacement):
		// visible people walk over to their new plans instead of jumping.
		p.trEpoch = p.epoch
		p.beginTransitions(simDT)
	}
	p.sinceSelect += realDT
	p.sincePush += realDT
	if !v.Valid || v.DetailRadiusM <= 0 || p.cap == 0 {
		if len(p.active) > 0 {
			p.setActive(p.next[:0])
		}
		if p.sentNonEmpty {
			p.batch.Npcs = p.batch.Npcs[:0]
			emit(&p.batch)
			p.sentNonEmpty = false
		}
		p.clearVehicles(emit)
		p.publish(start)
		return changed
	}
	moved := math.Hypot(v.Pos[0]-p.selPos[0], v.Pos[2]-p.selPos[2]) > reselectMove || v.DetailRadiusM != p.selR
	if !p.selected || p.sinceSelect >= selectInterval || moved || p.epoch != p.selEpoch {
		p.selectActive(simTime, v)
	}
	kept := 0
	for i := range p.active {
		n := &p.active[i]
		st, err := p.stateCached(int(n.res), simTime)
		if err != nil {
			p.planErrs++
			st = State{Away: true, Building: -1, Room: -1, Seg: -1}
		}
		// The door closes between selections. Retire the pedestrian
		// immediately, before avoidance or a clock-jump transition.
		if st.InCar {
			p.slot[n.res] = -1
			continue
		}
		n.far = st
		if n.tr.on {
			p.stepTransition(n, simTime)
		}
		if i != kept {
			p.active[kept] = *n
			p.slot[n.res] = int32(kept)
		}
		kept++
	}
	p.active = p.active[:kept]
	p.updateNear(simDT, v.Obstacles)
	p.nObstacles = len(v.Obstacles)
	if p.sincePush >= pushInterval {
		p.sincePush = math.Mod(p.sincePush, pushInterval)
		p.push(emit)
		p.pushVehicles(simTime, v, emit)
	}
	p.publish(start)
	return changed
}

// viewerPos is the selection focus.
type viewerPos struct{ x, z, r float64 }

// selectActive picks the people inside the detail radius, nearest first,
// up to the cap (ties by id). Active people stay active up to the radius
// plus hysteresis. Only people the resident index places near the viewer
// (and the active people) are evaluated.
func (p *Population) selectActive(simTime float64, v sim.ViewerState) {
	p.selected, p.sinceSelect, p.selPos, p.selR, p.selEpoch = true, 0, v.Pos, v.DetailRadiusM, p.epoch
	p.selGen++
	p.refreshIndex(simTime)
	p.cand = p.cand[:0]
	p.inRadius, p.away = 0, p.idx.away
	vp := viewerPos{v.Pos[0], v.Pos[2], v.DetailRadiusM}
	p.selectNear(simTime, vp, vp.r+hysteresis)
	for k := range p.active {
		p.consider(int(p.active[k].res), simTime, vp)
	}
	slices.SortFunc(p.cand, func(a, b cand) int { return cmp.Or(cmp.Compare(a.d, b.d), cmp.Compare(a.id, b.id)) })
	keep := p.cand[:min(len(p.cand), p.cap)]
	next := p.next[:0]
	for _, c := range keep {
		if s := p.slot[c.res]; s >= 0 {
			next = append(next, p.active[s])
		} else {
			next = append(next, near{res: c.res, entered: true, fresh: true})
		}
	}
	p.setActive(next)
	p.evictPlans()
}

// selectPos returns where selection sees resident i at sim time t: the plan
// position, or the rendered one while an active person is walking over to
// a changed plan (transition). visible is false for people off the map.
func (p *Population) selectPos(i int, t float64) (pos [3]float64, visible, ok bool) {
	st, err := p.stateCached(i, t)
	if err != nil {
		p.planErrs++
		return pos, false, false
	}
	if st.InCar {
		return st.Pos, false, true
	}
	if s := p.slot[i]; s >= 0 && p.active[s].tr.on {
		return p.active[s].pos, true, true
	}
	return st.Pos, !st.Away, true
}

// consider evaluates resident i once per selection and adds it to the
// candidates if it is within reach.
func (p *Population) consider(i int, t float64, v viewerPos) {
	if p.mark[i] == p.selGen {
		return
	}
	p.mark[i] = p.selGen
	pos, visible, ok := p.selectPos(i, t)
	if !ok || !visible {
		return
	}
	d := math.Hypot(pos[0]-v.x, pos[2]-v.z)
	if d <= v.r {
		p.inRadius++
	}
	lim := v.r
	if p.slot[i] >= 0 {
		lim += hysteresis
	}
	if d <= lim {
		p.cand = append(p.cand, cand{d: d, id: p.m.census.people[i].ID, res: int32(i)})
	}
}

// bruteCandidates is the reference selection (every resident evaluated):
// the sorted candidates, the in-radius and away counts selectActive must
// reproduce. Tests only.
func (p *Population) bruteCandidates(simTime float64, v sim.ViewerState) (cs []cand, inRadius, away int) {
	vp := viewerPos{v.Pos[0], v.Pos[2], v.DetailRadiusM}
	for i := range p.m.census.people {
		st, err := p.m.StateAt(i, simTime)
		if err != nil {
			continue
		}
		if st.Away {
			away++
		}
		if st.InCar {
			continue
		}
		pos, visible := st.Pos, !st.Away
		if s := p.slot[i]; s >= 0 && p.active[s].tr.on {
			pos, visible = p.active[s].pos, true
		}
		if !visible {
			continue
		}
		d := math.Hypot(pos[0]-vp.x, pos[2]-vp.z)
		if d <= vp.r {
			inRadius++
		}
		lim := vp.r
		if p.slot[i] >= 0 {
			lim += hysteresis
		}
		if d <= lim {
			cs = append(cs, cand{d: d, id: p.m.census.people[i].ID, res: int32(i)})
		}
	}
	slices.SortFunc(cs, func(a, b cand) int { return cmp.Or(cmp.Compare(a.d, b.d), cmp.Compare(a.id, b.id)) })
	return cs, inRadius, away
}

// setActive installs next as the active list (swapping buffers).
func (p *Population) setActive(next []near) {
	for _, n := range p.active {
		p.slot[n.res] = -1
	}
	p.active, p.next = next, p.active[:0]
	for i, n := range p.active {
		p.slot[n.res] = int32(i)
	}
}

// push emits NpcIdentity (entries), NpcPlace (entries and changes) and the
// NpcBatch of every active person.
func (p *Population) push(emit func(proto.Message)) {
	p.idMsg.People = p.idMsg.People[:0]
	p.placeMsg.Places = p.placeMsg.Places[:0]
	p.batch.Npcs = p.batch.Npcs[:0]
	blds := p.m.plan.Buildings()
	for i := range p.active {
		n := &p.active[i]
		id := uint64(p.m.census.people[n.res].ID)
		if n.entered {
			p.idMsg.People = append(p.idMsg.People, p.m.census.Identity(int(n.res)))
		}
		key := placeKey{building: n.bld, purpose: n.far.Purpose, storey: n.storey, room: n.roomTyp}
		if n.entered || !n.hasPlace || key != n.place {
			e := proto.NpcPlaceEntry{ID: id, Purpose: uint8(key.purpose), Storey: uint8(max(key.storey, 0)), Room: key.room}
			if key.building >= 0 {
				e.Building = uint64(blds[key.building].ID)
			}
			p.placeMsg.Places = append(p.placeMsg.Places, e)
			n.place, n.hasPlace = key, true
		}
		var flags uint8
		if n.bld >= 0 {
			flags |= 1
		}
		if n.entered {
			flags |= 2
		}
		n.entered = false
		// Working is the schedule. The desk pose only fits a seat.
		// Stand between appointments and converse with a patient in the room.
		pose := n.act
		if pose == ActWorking && n.bld >= 0 && p.m.census.roles[n.bld] == clinic {
			in := p.m.rooms.get(int(n.bld))
			if in.consult >= 0 && p.m.census.people[n.res].destination.idx == int32(in.consult) {
				pose = ActIdle
				for j := range p.active {
					visitor := &p.active[j]
					if visitor.bld == n.bld && visitor.far.Purpose == PurAppointment && visitor.act == ActTalking && visitor.far.Room == n.far.Room {
						pose = ActTalking
						break
					}
				}
			}
		}
		p.batch.Npcs = append(p.batch.Npcs, proto.Npc{ID: id, Pos: n.pos, Heading: float32(n.heading), Speed: float32(n.speed),
			Activity: uint8(pose), Flags: flags})
	}
	if len(p.idMsg.People) > 0 {
		emit(&p.idMsg)
	}
	if len(p.placeMsg.Places) > 0 {
		emit(&p.placeMsg)
	}
	if len(p.batch.Npcs) > 0 || p.sentNonEmpty {
		emit(&p.batch)
	}
	p.sentNonEmpty = len(p.batch.Npcs) > 0
}

func (p *Population) publish(start time.Time) {
	displaced := 0
	p.m.devMu.RLock()
	for _, d := range p.m.devs {
		if math.IsInf(d.Until, 1) {
			displaced++
		}
	}
	p.m.devMu.RUnlock()
	avoiding, waiting := 0, 0
	for i := range p.active {
		switch p.active[i].obs {
		case obsAvoid:
			avoiding++
		case obsWait:
			waiting++
		}
	}
	p.statsMu.Lock()
	p.stats.Active, p.stats.InRadius, p.stats.Away, p.stats.Displaced = len(p.active), p.inRadius, p.away, displaced
	p.stats.Obstacles, p.stats.Avoiding, p.stats.Waiting = p.nObstacles, avoiding, waiting
	p.stats.TickMicros = float64(time.Since(start).Nanoseconds()) / 1000
	p.statsMu.Unlock()
}

// Stats implements sim.Population.
func (p *Population) Stats() sim.PopulationStats {
	p.statsMu.Lock()
	defer p.statsMu.Unlock()
	return p.stats
}

// PlanErrors returns how many plan evaluations failed (0 unless a plan
// could not be built; such people are treated as away).
func (p *Population) PlanErrors() int { return p.planErrs }

// Active calls fn for each active person (resident index, rendered state).
func (p *Population) Active(fn func(res int, pos [3]float64, heading float64, act Activity, far State)) {
	for i := range p.active {
		n := &p.active[i]
		fn(int(n.res), n.pos, n.heading, n.act, n.far)
	}
}

// Info implements sim.Population: WorldInfo.info_json.population.
func (p *Population) Info(info map[string]any) {
	if p.m == nil {
		info["population"] = nil
		return
	}
	info["population"] = p.m.census.summary(p.m.graph, p.cap)
}

// ---------------------------------------------------------------- deviations

// checkStructures records households whose home became uninhabitable (or
// habitable again) since the last check. It reports whether the
// persistent deviations changed.
func (p *Population) checkStructures(cal float64) bool {
	oldEpoch := p.epoch
	m := p.m
	changed := false
	if p.src != nil {
		if v := p.src.StructureVersion(); v != p.structVer {
			p.structVer = v
			m.devMu.Lock()
			for bi, v := range m.venues {
				if len(v.staff) == 0 {
					continue
				}
				closed := p.src.BuildingIntegrity(m.census.blds[bi].ID) < Uninhabitable
				if closed != m.closed[bi] {
					m.closed[bi] = closed
					p.epoch++
				}
			}
			for hi := range m.census.households {
				h := &m.census.households[hi]
				integrity := p.src.BuildingIntegrity(m.census.blds[h.Building].ID)
				open := -1
				for i, d := range m.devs {
					if d.Household == int32(hi) && math.IsInf(d.Until, 1) {
						open = i
					}
				}
				switch {
				case integrity < Uninhabitable && open < 0:
					m.devs = append(m.devs, Displacement{Household: int32(hi), Since: cal, Until: math.Inf(1)})
					changed = true
				case integrity >= Uninhabitable && open >= 0:
					m.devs[open].Until = cal
					changed = true
				}
			}
			m.sortDevs()
			m.devMu.Unlock()
		}
	}
	// Forget windows that ended before yesterday: they no longer shape any
	// plan from today on.
	m.devMu.Lock()
	cut := float64(dayOf(cal)-1)*daySeconds + dayStartH*3600
	k := 0
	for _, d := range m.devs {
		if d.Until >= cut {
			m.devs[k] = d
			k++
		}
	}
	if k != len(m.devs) {
		changed = true
		m.devs = m.devs[:k]
	}
	m.devMu.Unlock()
	if changed {
		p.epoch++
	}
	if oldEpoch != p.epoch {
		m.resetTraffic()
	}
	return changed
}

func (m *Model) sortDevs() {
	slices.SortFunc(m.devs, func(a, b Displacement) int {
		return cmp.Or(cmp.Compare(a.Household, b.Household), cmp.Compare(a.Since, b.Since))
	})
}

// SetDisplacements replaces the deviation list (tests and restore).
func (m *Model) SetDisplacements(ds []Displacement) {
	m.devMu.Lock()
	m.devs = append(m.devs[:0], ds...)
	m.sortDevs()
	m.devMu.Unlock()
	m.resetTraffic()
}

// Displacements returns a copy of the deviation list.
func (m *Model) Displacements() []Displacement {
	m.devMu.RLock()
	defer m.devMu.RUnlock()
	return slices.Clone(m.devs)
}

type persisted struct {
	Mixed     bool           `json:"mixed_use,omitempty"`
	Version   int            `json:"v"`
	Displaced []persistedDev `json:"displaced"`
}

type persistedDev struct {
	Building string   `json:"building"` // building id (decimal)
	Since    float64  `json:"since"`
	Until    *float64 `json:"until,omitempty"` // absent while still displaced
}

// MarshalState implements sim.PopulationPersister: the displacement
// windows, keyed by building id.
func (p *Population) MarshalState() ([]byte, error) {
	out := persisted{Version: 1, Displaced: []persistedDev{}}
	if p.m != nil {
		out.Mixed = p.m.census.mixed
		for _, d := range p.m.Displacements() {
			pd := persistedDev{Building: strconv.FormatUint(uint64(p.m.census.blds[p.m.census.households[d.Household].Building].ID), 10), Since: d.Since}
			if !math.IsInf(d.Until, 1) {
				u := d.Until
				pd.Until = &u
			}
			out.Displaced = append(out.Displaced, pd)
		}
	}
	return json.Marshal(out)
}

// RestoreState implements sim.PopulationPersister.
func (p *Population) RestoreState(b []byte) error {
	var in persisted
	if err := json.Unmarshal(b, &in); err != nil {
		return fmt.Errorf("pop state: %w", err)
	}
	if in.Version != 1 {
		return fmt.Errorf("pop state: unknown version %d", in.Version)
	}
	if p.m == nil {
		return nil
	}
	byBuilding := map[world.EntityID]int32{}
	for hi, h := range p.m.census.households {
		byBuilding[p.m.census.blds[h.Building].ID] = int32(hi)
	}
	var ds []Displacement
	for _, pd := range in.Displaced {
		id, err := strconv.ParseUint(pd.Building, 10, 64)
		if err != nil {
			return fmt.Errorf("pop state: building %q: %w", pd.Building, err)
		}
		hi, ok := byBuilding[world.EntityID(id)]
		if !ok || math.IsNaN(pd.Since) || math.IsInf(pd.Since, 0) {
			return fmt.Errorf("pop state: no household in building %d", id)
		}
		d := Displacement{Household: hi, Since: pd.Since, Until: math.Inf(1)}
		if pd.Until != nil {
			d.Until = *pd.Until
		}
		ds = append(ds, d)
	}
	p.m.SetDisplacements(ds)
	p.epoch++
	return nil
}
