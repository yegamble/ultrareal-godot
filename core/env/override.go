package env

import (
	"fmt"
	"math"
)

// PresetNames lists the weather override presets (EnvControl "weather").
// "" / "auto" / "none" / null release the override; the natural weather
// fades back in.
func PresetNames() []string {
	return []string{"clear", "cloudy", "overcast", "rain", "storm", "snow", "fog"}
}

// override parameter vector indices.
const (
	oCloud = iota
	oPrecip
	oWind
	oFog
	oStorm
	oRH
	oFloor // weight of the "at least +3 C" temperature floor (rain)
	oCap   // weight of the "at most -3 C" temperature cap (snow)
	oN
)

// presetTargets are the override targets (cloud 0..1, precip mm/h, wind m/s,
// fog 0..1, storm 0..1, RH 0..1, floor/cap weights).
func presetTarget(name string) ([oN]float64, bool) {
	switch name {
	case "clear":
		return [oN]float64{0.05, 0, 2, 0, 0, 0.5, 0, 0}, true
	case "cloudy": // broken cloud, dry (overcast is a closed deck)
		return [oN]float64{0.7, 0, 3.5, 0, 0, 0.7, 0, 0}, true
	case "overcast":
		return [oN]float64{0.95, 0, 4, 0, 0, 0.8, 0, 0}, true
	case "rain":
		return [oN]float64{1, 4, 5, 0.05, 0, 0.95, 1, 0}, true
	case "storm":
		return [oN]float64{1, 18, 13, 0, 1, 0.95, 1, 0}, true
	case "snow":
		return [oN]float64{1, 2.5, 3, 0.1, 0, 0.9, 0, 1}, true
	case "fog":
		return [oN]float64{0.45, 0, 0.5, 0.9, 0, 1, 0, 0}, true
	}
	return [oN]float64{}, false
}

// oRange is the range of each parameter: it moves over its full range in BlendS.
func oRange(i int) float64 { return [oN]float64{1, 20, 15, 1, 1, 1, 1, 1}[i] }

// override is a weather override that blends in and out linearly in sim
// time. Its value at any time t >= T0 is analytic (no per-tick state), so
// the result is independent of tick sizes.
type override struct {
	Preset string      `json:"preset"` // "" = none (fading out)
	T0     float64     `json:"t0"`     // sim time of the last change
	W0     float64     `json:"w0"`     // blend weight at T0
	P0     [oN]float64 `json:"p0"`     // parameters at T0
}

func moveToward(a, b, maxStep float64) float64 {
	if d := b - a; math.Abs(d) <= maxStep {
		return b
	} else if d > 0 {
		return a + maxStep
	}
	return a - maxStep
}

// at returns the blend weight and parameters at sim time t.
func (o *override) at(t float64) (w float64, p [oN]float64) {
	el := max(0, t-o.T0)
	target := 0.0
	tp, ok := presetTarget(o.Preset)
	if ok {
		target = 1
	} else {
		tp = o.P0
	}
	w = moveToward(o.W0, target, el/BlendS)
	for i := range p {
		p[i] = moveToward(o.P0[i], tp[i], oRange(i)*el/BlendS)
	}
	return w, p
}

// set changes the preset at sim time t, continuing from the current blend.
func (o *override) set(name string, t float64) error {
	if name == "auto" || name == "none" {
		name = ""
	}
	target, ok := presetTarget(name)
	if name != "" && !ok {
		return fmt.Errorf("unknown weather preset %q (want one of %v, or \"auto\")", name, PresetNames())
	}
	w, p := o.at(t)
	if w == 0 && name != "" {
		p = target // fading in from nothing: start at the target
	}
	*o = override{Preset: name, T0: t, W0: w, P0: p}
	return nil
}

func (o *override) valid() bool {
	if _, ok := presetTarget(o.Preset); o.Preset != "" && !ok {
		return false
	}
	if math.IsNaN(o.T0) || math.IsInf(o.T0, 0) || !(o.W0 >= 0 && o.W0 <= 1) {
		return false
	}
	for _, v := range o.P0 {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			return false
		}
	}
	return true
}

// apply blends the override into the natural weather w at sim time t.
func (o *override) apply(w *Weather, t float64) {
	if o.Preset == "" && o.W0 == 0 {
		return
	}
	k, p := o.at(t)
	if k == 0 {
		return
	}
	gustRatio := 1.0
	if w.WindMS > 0 {
		gustRatio = w.GustMS / w.WindMS
	}
	w.Cloud = lerp(w.Cloud, p[oCloud], k)
	w.PrecipMMH = lerp(w.PrecipMMH, p[oPrecip], k)
	w.WindMS = lerp(w.WindMS, p[oWind], k)
	w.GustMS = w.WindMS * gustRatio
	w.Fog = lerp(w.Fog, p[oFog], k)
	w.Storm = lerp(w.Storm, p[oStorm], k)
	w.RH = lerp(w.RH, p[oRH], k)
	w.TempC += k * p[oFloor] * max(0, 3-w.TempC)
	w.TempC -= k * p[oCap] * max(0, w.TempC+3)
	w.DewC = min(w.DewC, w.TempC)
	w.SnowFrac = snowFraction(w.TempC)
}
