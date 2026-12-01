package env

import (
	"fmt"
	"math"
	"testing"

	"ultrareal/core/world"
)

// climateStats summarizes one simulated year sampled hourly.
type climateStats struct {
	meanT, julyT, janT                   float64
	cloud, rainHours, snowHours          float64
	fogHours, stormHours                 float64
	maxSnowDepth, meanWind, maxWind      float64
	annualPrecipMM, wetHours, minT, maxT float64
}

func (s climateStats) String() string {
	return fmt.Sprintf("T mean %.1f (Jan %.1f, Jul %.1f, min %.1f, max %.1f) cloud %.2f rain %.1f%% snow %.1f%% fog %.1f%% storm %.2f%% wet %.1f%% precip %.0f mm/yr maxSnow %.2f m wind %.1f (max %.1f)",
		s.meanT, s.janT, s.julyT, s.minT, s.maxT, s.cloud, 100*s.rainHours, 100*s.snowHours, 100*s.fogHours, 100*s.stormHours, 100*s.wetHours, s.annualPrecipMM, s.maxSnowDepth, s.meanWind, s.maxWind)
}

// simulateYear advances a model hour by hour through one year (starting at
// sim time 0 = 1 May) and gathers statistics.
func simulateYear(cfg world.Config) climateStats {
	m := New(cfg, 0)
	var s climateStats
	s.minT, s.maxT = math.Inf(1), math.Inf(-1)
	const n = 365 * 24
	var nJan, nJul float64
	for i := 1; i <= n; i++ {
		t := float64(i) * 3600
		st, _ := m.Advance(t, 3600)
		w := m.WeatherAt(t)
		tc := float64(st.TemperatureC)
		s.meanT += tc / n
		s.minT, s.maxT = math.Min(s.minT, tc), math.Max(s.maxT, tc)
		d := float64(st.DayOfYear)
		if d < 31 {
			s.janT += tc
			nJan++
		}
		if d >= 181 && d < 212 {
			s.julyT += tc
			nJul++
		}
		s.cloud += float64(st.CloudCover) / n
		if st.Rain > 0.02 {
			s.rainHours += 1.0 / n
		}
		if st.Snow > 0.02 {
			s.snowHours += 1.0 / n
		}
		if st.Fog > 0.3 {
			s.fogHours += 1.0 / n
		}
		if w.Storm > 0.3 {
			s.stormHours += 1.0 / n
		}
		if st.Wetness > 0.5 {
			s.wetHours += 1.0 / n
		}
		s.annualPrecipMM += w.PrecipMMH
		s.maxSnowDepth = math.Max(s.maxSnowDepth, float64(st.SnowDepthM))
		s.meanWind += w.WindMS / n
		s.maxWind = math.Max(s.maxWind, w.GustMS)
	}
	s.janT /= nJan
	s.julyT /= nJul
	return s
}

func TestClimatologyPlausible(t *testing.T) {
	if raceEnabled {
		t.Skip("long simulation; covered without -race")
	}
	cases := []struct {
		name    string
		climate float64
		check   func(s climateStats) string
	}{
		{"temperate", 0.5, func(s climateStats) string {
			switch {
			case s.meanT < 5 || s.meanT > 15:
				return "annual mean"
			case s.julyT-s.janT < 12:
				return "seasonal contrast"
			case s.cloud < 0.3 || s.cloud > 0.8:
				return "cloud cover"
			case s.rainHours < 0.04 || s.rainHours > 0.3:
				return "rain frequency"
			case s.annualPrecipMM < 300 || s.annualPrecipMM > 2500:
				return "annual precipitation"
			case s.fogHours < 0.003 || s.fogHours > 0.15:
				return "fog frequency"
			case s.stormHours == 0:
				return "no thunderstorms"
			case s.meanWind < 1.5 || s.meanWind > 8:
				return "mean wind"
			}
			return ""
		}},
		{"polar", 0.05, func(s climateStats) string {
			switch {
			case s.meanT > -5:
				return "too warm"
			case s.snowHours < 0.03:
				return "too little snow"
			case s.maxSnowDepth < 0.1:
				return "no snow pack"
			case s.stormHours > 0.001:
				return "thunderstorms in the arctic"
			}
			return ""
		}},
		{"tropical", 1, func(s climateStats) string {
			switch {
			case s.meanT < 22:
				return "too cold"
			case s.snowHours > 0:
				return "snow at sea level in the tropics"
			case s.stormHours < 0.005:
				return "too few thunderstorms"
			}
			return ""
		}},
	}
	for _, c := range cases {
		cfg := world.DefaultConfig("custom", 42)
		cfg.Climate = c.climate
		s := simulateYear(cfg)
		t.Logf("%s: %v", c.name, s)
		if msg := c.check(s); msg != "" {
			t.Errorf("%s climate implausible (%s): %v", c.name, msg, s)
		}
	}
}
