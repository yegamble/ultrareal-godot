package env

import (
	"math"
	"testing"

	"ultrareal/core/world"
)

func degOf(r float64) float64 { return r / deg }

func TestDeclinationKnownValues(t *testing.T) {
	// Day-of-year is 0-based (0 = 1 Jan 00:00); values at noon.
	cases := []struct {
		name string
		day  float64
		want float64 // degrees
		tol  float64
	}{
		{"March equinox (20 Mar)", 78.5, 0, 0.6},
		{"June solstice (21 Jun)", 171.5, 23.44, 0.1},
		{"September equinox (22 Sep)", 264.5, 0, 0.6},
		{"December solstice (21 Dec)", 354.5, -23.44, 0.1},
	}
	for _, c := range cases {
		if got := degOf(Declination(c.day)); math.Abs(got-c.want) > c.tol {
			t.Errorf("%s: declination %.3f deg, want %.2f +- %.2f", c.name, got, c.want, c.tol)
		}
	}
}

func TestSunPositionKnownCases(t *testing.T) {
	cases := []struct {
		name          string
		lat, day, hr  float64
		wantEl, tolEl float64 // degrees
		wantAz, tolAz float64 // degrees; tolAz < 0 skips
	}{
		{"equator, March equinox noon: overhead", 0, 78.5, 12, 90, 0.7, 0, -1},
		{"40N, June solstice noon", 40, 171.5, 12, 73.44, 0.15, 180, 0.01},
		{"51.48N (Greenwich), June solstice noon", 51.48, 171.5, 12, 61.96, 0.15, 180, 0.01},
		{"40N, December solstice noon", 40, 354.5, 12, 26.56, 0.15, 180, 0.01},
		{"80N, June solstice midnight: polar day", 80, 171.5, 0, 13.44, 0.2, 0, 0.01},
		{"80N, December solstice noon: polar night", 80, 354.5, 12, -13.44, 0.2, 180, 0.01},
		{"40N, equinox 06:00: sunrise in the east", 40, 78.5, 6, 0, 0.6, 90, 1},
		{"40N, equinox 18:00: sunset in the west", 40, 264.5, 18, 0, 0.6, 270, 1},
		{"equator, June solstice noon: sun in the north", 0, 171.5, 12, 66.56, 0.15, 0, 0.01},
	}
	for _, c := range cases {
		el, az := SunPosition(c.lat, c.day, c.hr)
		if math.Abs(degOf(el)-c.wantEl) > c.tolEl {
			t.Errorf("%s: elevation %.3f, want %.2f +- %.2f", c.name, degOf(el), c.wantEl, c.tolEl)
		}
		if c.tolAz >= 0 {
			d := math.Mod(math.Abs(degOf(az)-c.wantAz), 360)
			d = math.Min(d, 360-d)
			if d > c.tolAz {
				t.Errorf("%s: azimuth %.3f, want %.2f", c.name, degOf(az), c.wantAz)
			}
		}
	}
}

func TestPolarDayAndNight(t *testing.T) {
	// At 80N the sun never sets around the June solstice and never rises
	// around the December solstice; at 40N it does both every day.
	for h := 0.0; h < 24; h += 0.25 {
		if el, _ := SunPosition(80, 171.5, h); el <= 0 {
			t.Fatalf("80N June %vh: sun below horizon", h)
		}
		if el, _ := SunPosition(80, 354.5, h); el >= 0 {
			t.Fatalf("80N December %vh: sun above horizon", h)
		}
	}
	if el, _ := SunPosition(40, 171.5, 0); el >= 0 {
		t.Fatal("40N midnight: sun up")
	}
}

func TestSunDirectionFrame(t *testing.T) {
	// Noon at 40N: the sun is due south (+Z) and up; morning sun is east (+X).
	d := SunDirection(40, 171.5, 12)
	if math.Abs(math.Hypot(math.Hypot(d[0], d[1]), d[2])-1) > 1e-12 {
		t.Fatalf("not unit: %v", d)
	}
	if !(d[2] > 0 && d[1] > 0 && math.Abs(d[0]) < 1e-9) {
		t.Fatalf("noon sun at 40N should be south (+Z) and up: %v", d)
	}
	if m := SunDirection(40, 171.5, 8); m[0] <= 0 {
		t.Fatalf("morning sun should be east (+X): %v", m)
	}
}

func TestClimateDerivation(t *testing.T) {
	prev := math.Inf(1)
	for _, c := range []float64{0, 0.25, 0.5, 0.75, 1} {
		lat := LatitudeFor(c)
		if lat > prev || lat < 0 || lat > 90 {
			t.Fatalf("latitude not monotone/bounded at climate %v: %v", c, lat)
		}
		prev = lat
	}
	cfg := world.DefaultConfig("forest", 1)
	cl := NewClimate(cfg)
	if cl.LatitudeDeg < 45 || cl.LatitudeDeg > 55 {
		t.Fatalf("climate 0.5 should map to a cool-temperate latitude, got %v", cl.LatitudeDeg)
	}
	if cl.AnnualMeanC < 6 || cl.AnnualMeanC > 14 {
		t.Fatalf("temperate annual mean %v", cl.AnnualMeanC)
	}
	if s, w := cl.SeasonalMeanC(warmestDay), cl.SeasonalMeanC(warmestDay+182.5); s-w < 15 {
		t.Fatalf("seasonal contrast too small: %v vs %v", s, w)
	}
	if tl := cl.TreeLineM(); tl < 1200 || tl > 2600 {
		t.Fatalf("temperate tree line %v m", tl)
	}
	if got := TemperatureAt(15, 1000); math.Abs(got-8.5) > 1e-12 {
		t.Fatalf("lapse rate: %v", got)
	}
	if rh := RelativeHumidity(20, 20); rh != 1 {
		t.Fatalf("RH at dew point %v", rh)
	}
	// Magnus at 20 C: 23.37 hPa (WMO tables 23.39).
	if es := SaturationVaporPressure(20); math.Abs(es-23.37) > 0.05 {
		t.Fatalf("es(20C) = %v", es)
	}
}

func TestMoonPhase(t *testing.T) {
	const syn = 29.530588853 * DayS
	if p := MoonPhase(0, 0.25); p != 0.25 {
		t.Fatal(p)
	}
	if p := MoonPhase(syn/2, 0); math.Abs(p-0.5) > 1e-9 {
		t.Fatal(p)
	}
	if p := MoonPhase(-syn/4, 0); math.Abs(p-0.75) > 1e-9 {
		t.Fatal(p)
	}
}
