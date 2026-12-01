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

	epoch     uint32 // bumps when cached plans become stale
	structVer uint64
	plans     []cachedPlan
	planErrs  int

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

	idMsg    proto.NpcIdentity
	placeMsg proto.NpcPlace
	batch    proto.NpcBatch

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
	p.plans = make([]cachedPlan, n)
	p.slot = make([]int32, n)
	for i := range p.slot {
		p.slot[i] = -1
	}
	p.active = make([]near, 0, p.cap)
	p.next = make([]near, 0, p.cap)
	p.cand = make([]cand, 0, n)
	p.grid = newSpatial(p.cap)
	p.idMsg.People = make([]proto.NpcPerson, 0, p.cap)
	p.placeMsg.Places = make([]proto.NpcPlaceEntry, 0, p.cap)
	p.batch.Npcs = make([]proto.Npc, 0, p.cap)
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
	m := NewModel(w.Config, plan, ground, sky)
	if gerr != nil {
		return nil, fmt.Errorf("population ground: %w", gerr)
	}
	src, _ := w.Settlement.(StructureSource)
	return New(m, src, cap), nil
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
func (p *Population) EnvChanged() { p.epoch++ }

// stateCached evaluates resident res at sim time t from its cached plan.
func (p *Population) stateCached(res int, t float64) (State, error) {
	cal := t + p.m.sky.CalendarOffset()
	day := dayOf(cal)
	c := &p.plans[res]
	if !c.ok || c.day != day || c.epoch != p.epoch {
		if err := p.m.planDay(res, day, &c.plan); err != nil {
			c.ok = false
			return State{}, err
		}
		c.ok, c.day, c.epoch = true, day, p.epoch
	}
	return p.m.stateIn(res, &c.plan, cal)
}

func (p *Population) planOf(res int) *Plan { return &p.plans[res].plan }

// Advance implements sim.Population.
func (p *Population) Advance(simTime, simDT, realDT float64, v sim.ViewerState, emit func(proto.Message)) bool {
	if p.m == nil {
		return false
	}
	start := time.Now()
	changed := p.checkStructures(simTime + p.m.sky.CalendarOffset())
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
		p.publish(start)
		return changed
	}
	moved := math.Hypot(v.Pos[0]-p.selPos[0], v.Pos[2]-p.selPos[2]) > reselectMove || v.DetailRadiusM != p.selR
	if !p.selected || p.sinceSelect >= selectInterval || moved || p.epoch != p.selEpoch {
		p.selectActive(simTime, v)
	}
	for i := range p.active {
		n := &p.active[i]
		st, err := p.stateCached(int(n.res), simTime)
		if err != nil {
			p.planErrs++
			st = State{Away: true, Building: -1, Room: -1, Seg: -1}
		}
		n.far = st
	}
	p.updateNear(simDT)
	if p.sincePush >= pushInterval {
		p.sincePush = math.Mod(p.sincePush, pushInterval)
		p.push(emit)
	}
	p.publish(start)
	return changed
}

// selectActive picks the people inside the detail radius, nearest first,
// up to the cap (ties by id). Active people stay active up to the radius
// plus hysteresis.
func (p *Population) selectActive(simTime float64, v sim.ViewerState) {
	p.selected, p.sinceSelect, p.selPos, p.selR, p.selEpoch = true, 0, v.Pos, v.DetailRadiusM, p.epoch
	p.cand = p.cand[:0]
	p.inRadius, p.away = 0, 0
	r := v.DetailRadiusM
	for i := range p.m.census.people {
		st, err := p.stateCached(i, simTime)
		if err != nil {
			p.planErrs++
			continue
		}
		if st.Away {
			p.away++
			continue
		}
		d := math.Hypot(st.Pos[0]-v.Pos[0], st.Pos[2]-v.Pos[2])
		if d <= r {
			p.inRadius++
		}
		lim := r
		if p.slot[i] >= 0 {
			lim += hysteresis
		}
		if d <= lim {
			p.cand = append(p.cand, cand{d: d, id: p.m.census.people[i].ID, res: int32(i)})
		}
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
		p.batch.Npcs = append(p.batch.Npcs, proto.Npc{ID: id, Pos: n.pos, Heading: float32(n.heading), Speed: float32(n.speed),
			Activity: uint8(n.act), Flags: flags})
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
	p.statsMu.Lock()
	p.stats.Active, p.stats.InRadius, p.stats.Away, p.stats.Displaced = len(p.active), p.inRadius, p.away, displaced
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
	m := p.m
	changed := false
	if p.src != nil {
		if v := p.src.StructureVersion(); v != p.structVer {
			p.structVer = v
			m.devMu.Lock()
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
}

// Displacements returns a copy of the deviation list.
func (m *Model) Displacements() []Displacement {
	m.devMu.RLock()
	defer m.devMu.RUnlock()
	return slices.Clone(m.devs)
}

type persisted struct {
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
