package env

import (
	"encoding/json"
	"math"
	"strings"
	"testing"
)

// allQuantities sets every per-quantity override to a value far from the
// natural one.
const allQuantities = `{"weather":{"cloud_cover":0.2,"rain":0.6,"snow":0.3,"fog":0.5,"humidity":0.4,"lightning":0.8,` +
	`"wind_speed":20,"wind_dir_deg":135,"temperature_c":-12,"wetness":0.9,"snow_depth_m":0.3}}`

// TestQuantityOverridesReachTargets: every quantity is reachable from
// EnvControl and reaches its value (in EnvState units) one BlendS after it
// was set; before that it blends from the natural value.
func TestQuantityOverridesReachTargets(t *testing.T) {
	m := New(testCfg(5), 0)
	t0 := 0.5 * DayS
	advanceTo(m, 0, t0, 60)
	if err := m.Control([]byte(allQuantities)); err != nil {
		t.Fatal(err)
	}
	advanceTo(m, t0, t0+BlendS, 1)
	tf := t0 + BlendS
	w := m.WeatherAt(tf)
	st := m.State(tf)
	near := func(what string, got, want float64) {
		t.Helper()
		if math.Abs(got-want) > 1e-6 {
			t.Errorf("%s = %v, want %v", what, got, want)
		}
	}
	near("cloud_cover", float64(st.CloudCover), 0.2)
	near("rain", float64(st.Rain), 0.6)
	near("snow", float64(st.Snow), 0.3)
	near("fog", float64(st.Fog), 0.5)
	near("humidity", float64(st.Humidity), 0.4)
	near("lightning (storm intensity)", w.Storm, 0.8)
	near("wind_speed", w.WindMS, 20)
	near("wind_dir_deg", math.Mod(w.WindDir*180/math.Pi+360, 360), 135)
	near("temperature_c", float64(st.TemperatureC), -12)
	near("wetness", float64(st.Wetness), 0.9)
	near("snow_depth_m", float64(st.SnowDepthM), 0.3)
	// Wire wind vector points toward 135 deg (south-east: +X, +Z).
	if st.Wind[0] <= 0 || st.Wind[2] <= 0 {
		t.Errorf("wind vector %v does not blow toward the south-east", st.Wind)
	}
}

// TestQuantityOverridesBlendAtBoundedRate: setting, retargeting and
// releasing never jump: each quantity moves by at most its range per
// BlendS (plus the natural change) per second.
func TestQuantityOverridesBlendAtBoundedRate(t *testing.T) {
	m := New(testCfg(5), 0)
	t0 := 0.3 * DayS
	advanceTo(m, 0, t0, 60)
	steps := []string{`{"weather":{"cloud_cover":0.05,"temperature_c":35,"wind_speed":30}}`,
		`{"weather":{"cloud_cover":1,"temperature_c":-30,"wind_speed":0}}`, `{"weather":"auto"}`}
	tc := t0
	prev := m.WeatherAt(tc)
	for _, doc := range steps {
		if err := m.Control([]byte(doc)); err != nil {
			t.Fatal(err)
		}
		for k := 1; k <= int(BlendS)+5; k++ {
			ts := tc + float64(k)
			cur := m.WeatherAt(ts)
			if d := math.Abs(cur.Cloud - prev.Cloud); d > 1/BlendS+0.01 {
				t.Fatalf("%s: cloud jumps %v at +%d s", doc, d, k)
			}
			if d := math.Abs(cur.TempC - prev.TempC); d > 120/BlendS+0.05 {
				t.Fatalf("%s: temperature jumps %v at +%d s", doc, d, k)
			}
			if d := math.Abs(cur.WindMS - prev.WindMS); d > 60/BlendS+0.2 {
				t.Fatalf("%s: wind jumps %v at +%d s", doc, d, k)
			}
			prev = cur
		}
		tc += BlendS + 5
		advanceTo(m, tc-BlendS-5, tc, 5)
	}
}

// TestAutoReleasesEverything: "auto" releases the preset and every
// quantity; one BlendS later the weather is bit-identical to a world that
// was never overridden. A single quantity can be released with null or
// "auto" while the others stay.
func TestAutoReleasesEverything(t *testing.T) {
	m, natural := New(testCfg(9), 0), New(testCfg(9), 0)
	t0 := 0.4 * DayS
	advanceTo(m, 0, t0, 60)
	advanceTo(natural, 0, t0, 60)
	if err := m.Control([]byte(`{"weather":"storm"}`)); err != nil {
		t.Fatal(err)
	}
	if err := m.Control([]byte(allQuantities)); err != nil {
		t.Fatal(err)
	}
	t1 := t0 + BlendS
	advanceTo(m, t0, t1, 10)
	if err := m.Control([]byte(`{"weather":{"cloud_cover":null,"fog":"auto"}}`)); err != nil {
		t.Fatal(err)
	}
	t2 := t1 + BlendS
	advanceTo(m, t1, t2, 10)
	got := m.WeatherAt(t2)
	if got.WindMS != 20 || got.TempC != -12 {
		t.Fatalf("releasing cloud and fog released other quantities: %+v", got)
	}
	// Released cloud/fog fall back to the storm preset (still active).
	if got.Cloud != 1 || got.Fog != 0 {
		t.Fatalf("released quantities did not return to the preset: cloud %v fog %v", got.Cloud, got.Fog)
	}
	if err := m.Control([]byte(`{"weather":"auto"}`)); err != nil {
		t.Fatal(err)
	}
	t3 := t2 + BlendS
	advanceTo(m, t2, t3, 10)
	for _, ts := range []float64{t3, t3 + 1, t3 + 3600} {
		if a, b := m.WeatherAt(ts), natural.WeatherAt(ts); a != b {
			t.Fatalf("weather after auto differs from natural at %v:\n%+v\n%+v", ts, a, b)
		}
	}
}

// TestInvalidQuantitiesIgnored: invalid values and unknown names are
// reported while valid fields of the same document still apply.
func TestInvalidQuantitiesIgnored(t *testing.T) {
	m := New(testCfg(5), 0)
	err := m.Control([]byte(`{"time_scale":7,"weather":{"cloud_cover":0.3,"rain":7,"bogus":1,"fog":"thick","wind_dir_deg":360}}`))
	if err == nil {
		t.Fatal("no error")
	}
	for _, want := range []string{"weather.rain", "weather.bogus", "weather.fog"} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("error %q does not mention %s", err, want)
		}
	}
	if m.TimeScale() != 7 {
		t.Error("time_scale not applied")
	}
	if w := m.WeatherAt(BlendS); math.Abs(w.Cloud-0.3) > 1e-9 || math.Abs(w.WindDir) > 1e-9 {
		t.Errorf("valid quantities not applied: cloud %v dir %v", w.Cloud, w.WindDir)
	}
	if m.qs[qRain].active() || m.qs[qFog].active() {
		t.Error("invalid quantities were applied")
	}
}

// TestQuantityPersistence: overrides survive MarshalState / RestoreState
// mid-blend (identical continuation), and states saved before quantities
// existed still load.
func TestQuantityPersistence(t *testing.T) {
	m := New(testCfg(3), 0)
	t0 := 0.6 * DayS
	advanceTo(m, 0, t0, 60)
	if err := m.Control([]byte(allQuantities)); err != nil {
		t.Fatal(err)
	}
	ts := t0 + BlendS/3
	advanceTo(m, t0, ts, 7)
	b, err := m.MarshalState()
	if err != nil {
		t.Fatal(err)
	}
	r := New(testCfg(3), ts)
	if err := r.RestoreState(b); err != nil {
		t.Fatal(err)
	}
	for _, dt := range []float64{0, 10, BlendS, 5000} {
		if a, c := m.WeatherAt(ts+dt), r.WeatherAt(ts+dt); a != c {
			t.Fatalf("restored weather differs at +%v", dt)
		}
	}
	if a, c := m.State(ts+BlendS), r.State(ts+BlendS); a != c {
		t.Fatalf("restored state differs:\n%+v\n%+v", a, c)
	}
	// A state without "quantities" (saved by an older core).
	var raw map[string]any
	if err := json.Unmarshal(b, &raw); err != nil {
		t.Fatal(err)
	}
	delete(raw, "quantities")
	old, _ := json.Marshal(raw)
	o := New(testCfg(3), ts)
	if err := o.RestoreState(old); err != nil {
		t.Fatalf("old state: %v", err)
	}
	for i := range o.qs {
		if o.qs[i].active() {
			t.Fatal("old state restored an override")
		}
	}
	// Corrupt quantities are rejected.
	raw["quantities"] = map[string]any{"cloud_cover": map[string]any{"on": true, "t0": 0, "w0": 2, "v0": 0.1, "target": 0.1}}
	bad, _ := json.Marshal(raw)
	if err := New(testCfg(3), ts).RestoreState(bad); err == nil {
		t.Fatal("corrupt quantity accepted")
	}
}

// TestCloudyAndOvercastDistinct: the two presets reach different skies.
func TestCloudyAndOvercastDistinct(t *testing.T) {
	cl, ov := New(testCfg(5), 0), New(testCfg(5), 0)
	if err := cl.Control([]byte(`{"weather":"cloudy"}`)); err != nil {
		t.Fatal(err)
	}
	if err := ov.Control([]byte(`{"weather":"overcast"}`)); err != nil {
		t.Fatal(err)
	}
	a, b := cl.WeatherAt(BlendS), ov.WeatherAt(BlendS)
	if a.Cloud != 0.7 || b.Cloud != 0.95 || a.PrecipMMH != 0 || b.PrecipMMH != 0 {
		t.Fatalf("cloudy %+v overcast %+v", a, b)
	}
}
