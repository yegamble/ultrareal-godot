// Package env simulates time, seasons and weather. It is authoritative for
// the environment and deterministic from the world seed: the natural weather
// is a pure function of sim time, and the surface state (wetness, snow pack)
// is integrated on a fixed sim-time grid, so the state at a sim time does not
// depend on tick sizes.
//
// Model implements the engine's Environment interface (core/sim): the engine
// owns the clock (sim time, time scale, pause) and calls Advance on every
// Tick and Control on every EnvControl message.
package env

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/world"
)

// Defaults of a new world's calendar: 1 May, 09:00 local solar time at sim
// time 0.
const (
	StartDayOfYear = 120.0
	StartHour      = 9.0

	// PushIntervalS is the real-time interval between EnvState pushes while
	// ticking.
	PushIntervalS = 0.25
	// BlendS is the sim time a weather override needs to fade fully in or out.
	BlendS = 90.0
	// warmupS is how much weather history a new world integrates before its
	// start so that the surface state (snow pack, wetness) is plausible.
	warmupS = 60 * DayS
	// maxCatchUpS bounds the surface integration after a huge time jump:
	// the integration restarts this long before the target (the snow pack
	// has no memory longer than a year).
	maxCatchUpS  = YearS
	maxTimeScale = 1e6
)

// Model is the environment of one world. It is not safe for concurrent use
// (the engine calls it from its own goroutine only).
type Model struct {
	cl    Climate
	proc  process
	moon0 float64

	offset float64 // calendar seconds = sim time + offset
	ov     override
	qs     quantities // per-quantity overrides

	surf  surface // committed at gridT
	gridT float64 // sim time of the committed surface state (multiple of gridS)

	timeScale float64
	paused    bool

	lastT       float64 // sim time of the last Advance (current sim time)
	realAccum   float64 // real seconds since the last push
	dirty       bool    // state changed by Control since the last push
	strikeKm    float64 // nearest strike since the last push (0 = none)
	strikeScanT float64 // strikes are scanned up to this sim time
}

// New returns the environment of a world at sim time simTime. The surface
// state is spun up by integrating the weather of the preceding weeks.
func New(cfg world.Config, simTime float64) *Model {
	cl := NewClimate(cfg)
	m := &Model{
		cl:        cl,
		proc:      newProcess(cfg.Seed, cl, cfg.EnvComplexity == 0),
		moon0:     seed.Unit01(seed.Derive(cfg.Seed, seed.EnvEvents, kMoon)),
		offset:    StartDayOfYear*DayS + StartHour*3600,
		timeScale: 1,
		lastT:     simTime,
	}
	m.strikeScanT = simTime
	m.gridT = math.Floor((simTime-warmupS)/gridS) * gridS
	m.integrate(simTime)
	return m
}

// Factory adapts New to the engine's EnvironmentFactory signature (the
// returned value implements sim.Environment and its optional persistence).
func Factory(_ context.Context, cfg world.Config, simTime float64) (*Model, error) {
	if err := cfg.Validate(); err != nil {
		return nil, fmt.Errorf("env: %w", err)
	}
	return New(cfg, simTime), nil
}

// Climate returns the world's seasonal baseline.
func (m *Model) Climate() Climate { return m.cl }

// ---------------------------------------------------------------- calendar

// Calendar returns the fractional day of year [0, 365) and the local solar
// time in hours [0, 24) at sim time t.
func (m *Model) Calendar(t float64) (dayOfYear, hour float64) {
	c := t + m.offset
	y := math.Mod(c, YearS)
	if y < 0 {
		y += YearS
	}
	d := math.Mod(c, DayS)
	if d < 0 {
		d += DayS
	}
	return y / DayS, d / 3600
}

// SunDirection returns the unit vector toward the sun at sim time t (world
// space: Y up, +X east, -Z north).
func (m *Model) SunDirection(t float64) [3]float64 {
	d, h := m.Calendar(t)
	return SunDirection(m.cl.LatitudeDeg, d, h)
}

// MoonPhase returns the lunar phase at sim time t (0 new, 0.5 full).
func (m *Model) MoonPhase(t float64) float64 { return MoonPhase(t+m.offset, m.moon0) }

// ---------------------------------------------------------------- weather

// WeatherAt returns the weather at sim time t (natural process blended with
// the active override). t should not lie before the last control change.
func (m *Model) WeatherAt(t float64) Weather { return m.weather(t, true) }

func (m *Model) weather(t float64, gusts bool) Weather {
	d, h := m.Calendar(t)
	w := m.proc.at(t, d, h, gusts)
	m.ov.apply(&w, t)
	m.qs.apply(&w, t)
	return w
}

// TemperatureAt returns the air temperature at sim time t and altitude altM
// (the weather's sea-level temperature shifted by the lapse rate).
func (m *Model) TemperatureAt(t, altM float64) float64 {
	return TemperatureAt(m.weather(t, false).TempC, altM)
}

// integrate advances the committed surface state on the fixed grid up to the
// last grid point at or before t.
func (m *Model) integrate(t float64) {
	if t-m.gridT > maxCatchUpS+gridS {
		m.gridT = math.Floor((t-maxCatchUpS)/gridS) * gridS
		m.surf = surface{}
	}
	for m.gridT+gridS <= t {
		m.stepSurface(&m.surf, m.gridT, gridS)
		m.gridT += gridS
	}
}

func (m *Model) stepSurface(s *surface, t0, h float64) {
	mid := t0 + h/2
	w := m.weather(mid, false)
	d, hr := m.Calendar(mid)
	el, _ := SunPosition(m.cl.LatitudeDeg, d, hr)
	s.step(&w, el, h)
}

// SurfaceAt returns the surface state at sim time t >= the last Advance:
// the committed grid state plus a partial step (not committed).
func (m *Model) surfaceAt(t float64) surface {
	m.integrate(t)
	s := m.surf
	if r := t - m.gridT; r > 0 {
		m.stepSurface(&s, m.gridT, r)
	}
	return s
}

// ---------------------------------------------------------------- lightning

const (
	strikeSlotS  = 1.0  // lightning is decided per sim second
	stormSampleS = 30.0 // storm intensity is sampled at this spacing
	maxScanS     = 3600 // at most the last hour of a long step is scanned
	strikeRate   = 0.12 // strikes per second at full storm intensity (~7/min)
	strikeMaxKm  = 15.0 // audible range
)

// Strikes calls fn for every lightning strike in the sim-time interval
// (t0, t1], in time order, with its distance from the viewer area in km.
// Strikes are a pure function of (seed, slot, weather), so they are the
// same however the interval is split.
func (m *Model) Strikes(t0, t1 float64, fn func(t, distKm float64)) {
	if t1-t0 > maxScanS {
		t0 = t1 - maxScanS
	}
	s0 := int64(math.Floor(t0/strikeSlotS)) + 1
	s1 := int64(math.Floor(t1 / strikeSlotS))
	storm, sampled := 0.0, int64(math.MinInt64)
	for s := s0; s <= s1; s++ {
		ts := float64(s) * strikeSlotS
		if k := int64(math.Floor(ts / stormSampleS)); k != sampled {
			sampled = k
			storm = m.weather(float64(k)*stormSampleS, false).Storm
		}
		if storm <= 0 {
			continue
		}
		h := seed.Mix64(m.proc.sLgt ^ uint64(s)*0x9e3779b97f4a7c15)
		if seed.Unit01(h) < strikeRate*storm*storm*strikeSlotS {
			u := seed.Unit01(seed.Mix64(h + 0x632be59bd9b4e019))
			fn(ts, max(0.2, strikeMaxKm*math.Sqrt(u))) // uniform over the disc
		}
	}
}

// ---------------------------------------------------------------- engine API

// Advance moves the model to simTime, dt sim seconds after the previous
// call (sim.Environment). It returns the current state and whether the
// engine should push it now: every PushIntervalS of real time while
// ticking, immediately after a Control change and on lightning strikes.
func (m *Model) Advance(simTime, dt float64) (proto.EnvState, bool) {
	if math.IsNaN(simTime) || math.IsInf(simTime, 0) {
		return m.State(m.lastT), false
	}
	if simTime > m.lastT {
		m.Strikes(max(m.lastT, m.strikeScanT), simTime, func(_, km float64) {
			if m.strikeKm == 0 || km < m.strikeKm {
				m.strikeKm = km
			}
		})
		m.strikeScanT = simTime
		m.lastT = simTime
	}
	if dt > 0 && m.timeScale > 0 {
		m.realAccum += dt / m.timeScale
	}
	st := m.State(m.lastT)
	regular := m.realAccum >= PushIntervalS-1e-9
	push := m.dirty || regular || m.strikeKm > 0
	if push {
		st.Lightning = float32(m.strikeKm)
		if regular { // keep the remainder so the average rate is exact
			m.realAccum = min(m.realAccum-PushIntervalS, PushIntervalS)
		}
		m.dirty, m.strikeKm = false, 0
	}
	return st, push
}

// State returns the wire state at sim time t (>= the last Advance). The
// Lightning field is left 0; Advance fills it.
func (m *Model) State(t float64) proto.EnvState {
	w := m.weather(t, true)
	s := m.surfaceAt(t)
	d, h := m.Calendar(t)
	sun := SunDirection(m.cl.LatitudeDeg, d, h)
	snowRate := w.PrecipMMH * w.SnowFrac
	wet, depth := m.qs.surface(s.Wetness(), s.DepthM, t)
	return proto.EnvState{
		SimTimeS:     t,
		TimeOfDayH:   float32(h),
		DayOfYear:    float32(d),
		SunDir:       [3]float32{float32(sun[0]), float32(sun[1]), float32(sun[2])},
		Wind:         [3]float32{float32(w.GustMS * math.Sin(w.GustDir)), 0, float32(-w.GustMS * math.Cos(w.GustDir))},
		TemperatureC: float32(w.TempC),
		Humidity:     float32(w.RH),
		CloudCover:   float32(w.Cloud),
		Rain:         float32(clamp01((w.PrecipMMH - snowRate) / RainFullMMH)),
		Snow:         float32(clamp01(snowRate / SnowFullMMH)),
		Fog:          float32(w.Fog),
		Wetness:      float32(wet),
		SnowDepthM:   float32(depth),
	}
}

// Wire normalization of precipitation: the EnvState rain value is the rain
// rate divided by RainFullMMH, snow is the liquid-equivalent snowfall rate
// divided by SnowFullMMH, both clamped to [0, 1].
const (
	RainFullMMH = 10.0
	SnowFullMMH = 5.0
)

// control is the EnvControl JSON document. "weather" is a preset name
// ("auto", "" or null release every override), or an object of
// per-quantity overrides (QuantityNames; a number sets, null or "auto"
// releases one) that may also carry "preset".
type control struct {
	TimeScale  *float64        `json:"time_scale"`
	Paused     *bool           `json:"paused"`
	TimeOfDayH *float64        `json:"set_time_of_day_h"`
	DayOfYear  *float64        `json:"set_day_of_year"`
	Weather    json.RawMessage `json:"weather"`
}

// Control applies an EnvControl document at the current sim time
// (sim.Environment). Invalid fields are rejected with an error; valid fields
// in the same document are still applied.
func (m *Model) Control(doc []byte) error {
	var raw map[string]json.RawMessage
	if err := json.Unmarshal(doc, &raw); err != nil {
		return fmt.Errorf("env control: %w", err)
	}
	var c control
	if err := json.Unmarshal(doc, &c); err != nil {
		return fmt.Errorf("env control: %w", err)
	}
	if v, ok := raw["weather"]; ok && len(c.Weather) == 0 {
		c.Weather = v // explicit null
	}
	t := m.lastT
	m.integrate(t)
	var errs []error
	if c.TimeScale != nil {
		if v := *c.TimeScale; math.IsNaN(v) || v < 0 || v > maxTimeScale {
			errs = append(errs, fmt.Errorf("time_scale %v out of [0, %g]", v, maxTimeScale))
		} else {
			m.timeScale = v
		}
	}
	if c.Paused != nil {
		m.paused = *c.Paused
	}
	if c.DayOfYear != nil {
		if v := *c.DayOfYear; math.IsNaN(v) || v < 0 || v >= YearDays {
			errs = append(errs, fmt.Errorf("set_day_of_year %v out of [0, 365)", v))
		} else {
			cal := t + m.offset
			yearStart := math.Floor(cal/YearS) * YearS
			_, h := m.Calendar(t)
			m.offset = yearStart + math.Floor(v)*DayS + h*3600 - t
		}
	}
	if c.TimeOfDayH != nil {
		if v := *c.TimeOfDayH; math.IsNaN(v) || v < 0 || v >= 24 {
			errs = append(errs, fmt.Errorf("set_time_of_day_h %v out of [0, 24)", v))
		} else {
			cal := t + m.offset
			dayStart := math.Floor(cal/DayS) * DayS
			m.offset = dayStart + v*3600 - t
		}
	}
	if len(c.Weather) > 0 {
		errs = append(errs, m.controlWeather(c.Weather, t)...)
	}
	m.dirty = true
	return errors.Join(errs...)
}

// isAuto reports whether a JSON value releases an override.
func isAuto(v json.RawMessage) bool {
	var s *string
	if json.Unmarshal(v, &s) != nil {
		return false
	}
	return s == nil || *s == "" || *s == "auto" || *s == "none"
}

// controlWeather applies the "weather" field at sim time t.
func (m *Model) controlWeather(v json.RawMessage, t float64) []error {
	if isAuto(v) { // automatic weather: release the preset and every quantity
		m.ov.set("", t)
		m.qs.releaseAll(t)
		return nil
	}
	var name string
	if json.Unmarshal(v, &name) == nil {
		if err := m.ov.set(name, t); err != nil {
			return []error{err}
		}
		return nil
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(v, &fields); err != nil {
		return []error{fmt.Errorf("weather: want a preset name or an object of quantities: %w", err)}
	}
	var errs []error
	keys := make([]string, 0, len(fields))
	for k := range fields {
		keys = append(keys, k)
	}
	slices.Sort(keys) // deterministic error order
	for _, k := range keys {
		fv := fields[k]
		if k == "preset" {
			if isAuto(fv) {
				m.ov.set("", t)
			} else if err := json.Unmarshal(fv, &name); err != nil {
				errs = append(errs, fmt.Errorf("weather.preset: %w", err))
			} else if err := m.ov.set(name, t); err != nil {
				errs = append(errs, err)
			}
			continue
		}
		i := quantityIndex(k)
		if i < 0 {
			errs = append(errs, fmt.Errorf("weather.%s: unknown quantity (want one of %v or preset)", k, QuantityNames()))
			continue
		}
		if isAuto(fv) {
			m.qs.release(i, t)
			continue
		}
		var x float64
		if err := json.Unmarshal(fv, &x); err != nil {
			errs = append(errs, fmt.Errorf("weather.%s: %w", k, err))
			continue
		}
		if err := m.qs.set(i, x, t); err != nil {
			errs = append(errs, err)
		}
	}
	return errs
}

// TimeScale and Paused mirror the engine's clock settings (informational).
func (m *Model) TimeScale() float64 { return m.timeScale }

// Paused reports whether the last control paused the clock.
func (m *Model) Paused() bool { return m.paused }

// ---------------------------------------------------------------- persistence

// persisted is the environment's part of the world meta.
type persisted struct {
	Version    int                  `json:"v"`
	OffsetS    float64              `json:"calendar_offset_s"`
	Override   override             `json:"override"`
	Quantities map[string]qOverride `json:"quantities,omitempty"` // absent in states saved before per-quantity overrides
	GridT      float64              `json:"grid_t"`
	Surface    surface              `json:"surface"`
}

// MarshalState returns the environment state to store in the world meta:
// calendar offset, weather override, and the surface state.
func (m *Model) MarshalState() ([]byte, error) {
	return json.Marshal(persisted{Version: 1, OffsetS: m.offset, Override: m.ov, Quantities: m.qs.marshal(), GridT: m.gridT, Surface: m.surf})
}

// RestoreState loads a state written by MarshalState. It must be called
// right after New with the same sim time the state was saved at.
func (m *Model) RestoreState(b []byte) error {
	var p persisted
	if err := json.Unmarshal(b, &p); err != nil {
		return fmt.Errorf("env state: %w", err)
	}
	if p.Version != 1 {
		return fmt.Errorf("env state: unsupported version %d", p.Version)
	}
	finite := func(v float64) bool { return !math.IsNaN(v) && !math.IsInf(v, 0) }
	if !finite(p.OffsetS) || !finite(p.GridT) || !p.Surface.sane() || p.GridT > m.lastT+gridS || !p.Override.valid() {
		return errors.New("env state: invalid values")
	}
	var qs quantities
	if err := qs.restore(p.Quantities); err != nil {
		return fmt.Errorf("env state: %w", err)
	}
	m.offset, m.ov, m.qs, m.gridT, m.surf = p.OffsetS, p.Override, qs, p.GridT, p.Surface
	m.integrate(m.lastT)
	m.dirty = true
	return nil
}
