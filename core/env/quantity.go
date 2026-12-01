package env

import (
	"fmt"
	"math"
	"slices"
)

// Per-quantity weather overrides (EnvControl "weather": {"<field>": value}).
// Each quantity blends in and out like a preset: its weight moves 0 <-> 1
// over BlendS of sim time and a changed target moves at a bounded rate (the
// quantity's full range per BlendS). Values are analytic in sim time since
// the last change, so results do not depend on tick sizes. They apply on
// top of the natural weather and the preset override. Wetness and snow
// depth override the reported surface state; the integrated surface state
// underneath is not changed (it fades back in when released), while
// overridden rain, snow and temperature do feed the integration.

// Quantity indices.
const (
	qCloud = iota
	qRain
	qSnow
	qFog
	qHumidity
	qLightning
	qWindSpeed
	qWindDir
	qTemp
	qWetness
	qSnowDepth
	qN
)

// quantitySpec describes one overridable quantity in wire units (those of
// EnvState).
type quantitySpec struct {
	name     string
	lo, hi   float64
	circular bool // degrees, wraps at hi
}

var quantitySpecs = [qN]quantitySpec{
	qCloud:     {"cloud_cover", 0, 1, false},
	qRain:      {"rain", 0, 1, false},          // rain rate / RainFullMMH
	qSnow:      {"snow", 0, 1, false},          // snowfall rate (liquid equivalent) / SnowFullMMH
	qFog:       {"fog", 0, 1, false},           // visibility = FogVisibilityM(fog)
	qHumidity:  {"humidity", 0, 1, false},      // relative humidity
	qLightning: {"lightning", 0, 1, false},     // thunderstorm intensity (strike rate ~ intensity^2)
	qWindSpeed: {"wind_speed", 0, 60, false},   // m/s, mean 10 m wind (gusts scale with it)
	qWindDir:   {"wind_dir_deg", 0, 360, true}, // direction the wind blows toward, clockwise from north (-Z)
	qTemp:      {"temperature_c", -60, 60, false},
	qWetness:   {"wetness", 0, 1, false},
	qSnowDepth: {"snow_depth_m", 0, 5, false},
}

// QuantityNames lists the per-quantity override fields.
func QuantityNames() []string {
	out := make([]string, qN)
	for i, s := range quantitySpecs {
		out[i] = s.name
	}
	return out
}

func quantityIndex(name string) int {
	return slices.IndexFunc(quantitySpecs[:], func(s quantitySpec) bool { return s.name == name })
}

// qOverride is the blend state of one quantity.
type qOverride struct {
	On     bool    `json:"on"`     // false: fading out (or never set)
	T0     float64 `json:"t0"`     // sim time of the last change
	W0     float64 `json:"w0"`     // weight at T0
	V0     float64 `json:"v0"`     // value at T0
	Target float64 `json:"target"` // value the override moves toward
}

// angleToward moves angle a (degrees) toward b along the shorter arc by at
// most maxStep, result in [0, 360).
func angleToward(a, b, maxStep float64) float64 {
	d := math.Remainder(b-a, 360)
	if math.Abs(d) <= maxStep {
		return b
	}
	return math.Mod(a+math.Copysign(maxStep, d)+360, 360)
}

func (q *qOverride) at(i int, t float64) (w, v float64) {
	el := max(0, t-q.T0)
	target := 0.0
	if q.On {
		target = 1
	}
	w = moveToward(q.W0, target, el/BlendS)
	sp := quantitySpecs[i]
	step := (sp.hi - sp.lo) * el / BlendS
	if sp.circular {
		return w, angleToward(q.V0, q.Target, step)
	}
	return w, moveToward(q.V0, q.Target, step)
}

func (q *qOverride) active() bool { return q.On || q.W0 > 0 }

// quantities are the per-quantity overrides of a world.
type quantities [qN]qOverride

// set starts (or retargets) the override of quantity i at sim time t.
func (qs *quantities) set(i int, v, t float64) error {
	sp := quantitySpecs[i]
	if math.IsNaN(v) || math.IsInf(v, 0) || v < sp.lo || v > sp.hi {
		return fmt.Errorf("weather.%s %v out of [%g, %g]", sp.name, v, sp.lo, sp.hi)
	}
	if sp.circular {
		v = math.Mod(v, sp.hi)
	}
	q := &qs[i]
	w, cur := q.at(i, t)
	if w == 0 {
		cur = v // fading in from nothing: start at the target
	}
	*q = qOverride{On: true, T0: t, W0: w, V0: cur, Target: v}
	return nil
}

// release lets quantity i fade back to the natural value.
func (qs *quantities) release(i int, t float64) {
	q := &qs[i]
	if !q.active() {
		return
	}
	w, cur := q.at(i, t)
	*q = qOverride{On: false, T0: t, W0: w, V0: cur, Target: cur}
}

func (qs *quantities) releaseAll(t float64) {
	for i := range qs {
		qs.release(i, t)
	}
}

// weight returns the blend weight and value of quantity i at t (0 when not
// overridden).
func (qs *quantities) weight(i int, t float64) (float64, float64) {
	q := &qs[i]
	if !q.active() {
		return 0, 0
	}
	return q.at(i, t)
}

// apply blends the atmospheric overrides into w at sim time t.
func (qs *quantities) apply(w *Weather, t float64) {
	if k, v := qs.weight(qTemp, t); k > 0 {
		w.TempC = lerp(w.TempC, v, k)
		w.DewC = min(w.DewC, w.TempC)
		w.SnowFrac = snowFraction(w.TempC)
	}
	if k, v := qs.weight(qCloud, t); k > 0 {
		w.Cloud = lerp(w.Cloud, v, k)
	}
	kr, vr := qs.weight(qRain, t)
	ks, vs := qs.weight(qSnow, t)
	if kr > 0 || ks > 0 {
		rain := w.PrecipMMH * (1 - w.SnowFrac)
		snow := w.PrecipMMH * w.SnowFrac
		rain = lerp(rain, vr*RainFullMMH, kr)
		snow = lerp(snow, vs*SnowFullMMH, ks)
		w.PrecipMMH = rain + snow
		if w.PrecipMMH > 0 {
			w.SnowFrac = snow / w.PrecipMMH
		}
	}
	if k, v := qs.weight(qFog, t); k > 0 {
		w.Fog = lerp(w.Fog, v, k)
	}
	if k, v := qs.weight(qHumidity, t); k > 0 {
		w.RH = lerp(w.RH, v, k)
	}
	if k, v := qs.weight(qLightning, t); k > 0 {
		w.Storm = lerp(w.Storm, v, k)
	}
	if k, v := qs.weight(qWindSpeed, t); k > 0 {
		ratio := 1.0
		if w.WindMS > 0 {
			ratio = w.GustMS / w.WindMS
		}
		w.WindMS = lerp(w.WindMS, v, k)
		w.GustMS = w.WindMS * ratio
	}
	if k, v := qs.weight(qWindDir, t); k > 0 {
		turb := w.GustDir - w.WindDir
		d := math.Remainder(v*math.Pi/180-w.WindDir, 2*math.Pi)
		w.WindDir += k * d
		w.GustDir = w.WindDir + turb
	}
}

// surface returns the reported wetness and snow depth with the overrides
// blended in.
func (qs *quantities) surface(wet, depth, t float64) (float64, float64) {
	if k, v := qs.weight(qWetness, t); k > 0 {
		wet = lerp(wet, v, k)
	}
	if k, v := qs.weight(qSnowDepth, t); k > 0 {
		depth = lerp(depth, v, k)
	}
	return wet, depth
}

// marshal returns the active overrides by name (nil if none).
func (qs *quantities) marshal() map[string]qOverride {
	var m map[string]qOverride
	for i, q := range qs {
		if q.active() {
			if m == nil {
				m = map[string]qOverride{}
			}
			m[quantitySpecs[i].name] = q
		}
	}
	return m
}

// restore installs persisted overrides, validating every value.
func (qs *quantities) restore(m map[string]qOverride) error {
	var out quantities
	for name, q := range m {
		i := quantityIndex(name)
		if i < 0 {
			return fmt.Errorf("unknown weather quantity %q", name)
		}
		sp := quantitySpecs[i]
		in := func(v float64) bool { return v >= sp.lo && v <= sp.hi }
		if math.IsNaN(q.T0) || math.IsInf(q.T0, 0) || !(q.W0 >= 0 && q.W0 <= 1) || !in(q.V0) || !in(q.Target) {
			return fmt.Errorf("invalid weather quantity %q", name)
		}
		out[i] = q
	}
	*qs = out
	return nil
}
