package env

import (
	"math"
	"math/rand/v2"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/world"
)

func testCfg(seed uint64) world.Config { return world.DefaultConfig("custom", seed) }

// stateFields flattens the comparable wire fields (Lightning excluded: it
// is per-push).
func stateFields(s proto.EnvState) []float64 {
	return []float64{s.SimTimeS, float64(s.TimeOfDayH), float64(s.DayOfYear),
		float64(s.SunDir[0]), float64(s.SunDir[1]), float64(s.SunDir[2]),
		float64(s.Wind[0]), float64(s.Wind[1]), float64(s.Wind[2]),
		float64(s.TemperatureC), float64(s.Humidity), float64(s.CloudCover),
		float64(s.Rain), float64(s.Snow), float64(s.Fog), float64(s.Wetness), float64(s.SnowDepthM)}
}

func checkSane(t *testing.T, s proto.EnvState) {
	t.Helper()
	for i, v := range stateFields(s) {
		if math.IsNaN(v) || math.IsInf(v, 0) {
			t.Fatalf("field %d not finite: %+v", i, s)
		}
	}
	in01 := func(name string, v float32) {
		if v < 0 || v > 1 {
			t.Fatalf("%s = %v out of [0,1] at t=%v", name, v, s.SimTimeS)
		}
	}
	in01("humidity", s.Humidity)
	in01("cloud", s.CloudCover)
	in01("rain", s.Rain)
	in01("snow", s.Snow)
	in01("fog", s.Fog)
	in01("wetness", s.Wetness)
	if s.SnowDepthM < 0 || s.SnowDepthM > 5 {
		t.Fatalf("snow depth %v", s.SnowDepthM)
	}
	if s.TemperatureC < -70 || s.TemperatureC > 55 {
		t.Fatalf("temperature %v", s.TemperatureC)
	}
	if w := math.Hypot(float64(s.Wind[0]), float64(s.Wind[2])); w > 60 {
		t.Fatalf("wind %v", w)
	}
	if s.TimeOfDayH < 0 || s.TimeOfDayH >= 24 || s.DayOfYear < 0 || s.DayOfYear >= 365 {
		t.Fatalf("calendar %v %v", s.TimeOfDayH, s.DayOfYear)
	}
	if n := math.Sqrt(float64(s.SunDir[0]*s.SunDir[0] + s.SunDir[1]*s.SunDir[1] + s.SunDir[2]*s.SunDir[2])); math.Abs(n-1) > 1e-5 {
		t.Fatalf("sun dir not unit: %v", s.SunDir)
	}
}

// advanceTo ticks m to exactly target with the given sim step (the last
// step is shortened).
func advanceTo(m *Model, from, target, step float64) {
	for t := from; t < target; {
		next := math.Min(t+step, target)
		m.Advance(next, next-t)
		t = next
	}
}

func TestDeterministicPerSeed(t *testing.T) {
	a, b, c := New(testCfg(7), 0), New(testCfg(7), 0), New(testCfg(8), 0)
	same, diff := 0, 0
	for i := 1; i <= 200; i++ {
		tt := float64(i) * 1800
		sa, _ := a.Advance(tt, 1800)
		sb, _ := b.Advance(tt, 1800)
		sc, _ := c.Advance(tt, 1800)
		if !reflect.DeepEqual(sa, sb) {
			t.Fatalf("same seed differs at %v:\n%+v\n%+v", tt, sa, sb)
		}
		same++
		if sa.CloudCover != sc.CloudCover || sa.Wind != sc.Wind {
			diff++
		}
	}
	if diff < same/2 {
		t.Fatalf("different seeds give mostly identical weather (%d/%d differ)", diff, same)
	}
}

func TestTickSizeIndependence(t *testing.T) {
	// The state at a sim time must not depend on how sim time was split
	// into ticks, including control changes made at the same sim times.
	const target = 3 * DayS
	ctls := []struct {
		t   float64
		doc string
	}{{1.25 * DayS, `{"weather":"snow"}`}, {1.25*DayS + 7200, `{"weather":"rain"}`}, {2*DayS + 33.3, `{"set_time_of_day_h":4.5}`}}
	run := func(step func(r *rand.Rand) float64, seed uint64) *Model {
		m := New(testCfg(3), 0)
		r := rand.New(rand.NewPCG(seed, 1))
		t, k := 0.0, 0
		for t < target {
			next := math.Min(t+step(r), target)
			if k < len(ctls) && next >= ctls[k].t {
				next = ctls[k].t
			}
			m.Advance(next, next-t)
			t = next
			if k < len(ctls) && t == ctls[k].t {
				if err := m.Control([]byte(ctls[k].doc)); err != nil {
					panic(err)
				}
				k++
			}
		}
		return m
	}
	fixed := run(func(*rand.Rand) float64 { return 1.0 / 60 * 600 }, 1) // 10 s ticks
	random := run(func(r *rand.Rand) float64 { return 0.5 + r.Float64()*900 }, 2)
	big := run(func(*rand.Rand) float64 { return 7 * 3600 }, 3)
	sf := stateFields(fixed.State(target))
	for name, m := range map[string]*Model{"random": random, "big": big} {
		if got := stateFields(m.State(target)); !reflect.DeepEqual(sf, got) {
			t.Errorf("%s ticks differ from fixed ticks:\n%v\n%v", name, sf, got)
		}
	}
	if fixed.surf.SWEMM == 0 && fixed.surf.WaterMM == 0 {
		t.Fatal("test exercised no surface state")
	}
}

func TestWeatherIsPureFunctionOfSimTime(t *testing.T) {
	a := New(testCfg(11), 0)
	b := New(testCfg(11), 0)
	advanceTo(b, 0, 2*DayS, 1234.5)
	for _, tt := range []float64{2 * DayS, 2*DayS + 1, 2.5 * DayS} {
		if wa, wb := a.WeatherAt(tt), b.WeatherAt(tt); wa != wb {
			t.Fatalf("weather at %v depends on history:\n%+v\n%+v", tt, wa, wb)
		}
	}
}

func TestSurfaceMonotoneResponses(t *testing.T) {
	base := Weather{TempC: 10, DewC: 5, RH: 0.7, WindMS: 3, Cloud: 0.9}
	rain := base
	rain.PrecipMMH = 2
	var dry, wet surface
	dry.WaterMM, wet.WaterMM = 0.2, 0.2
	dry.step(&base, 0.3, 600)
	wet.step(&rain, 0.3, 600)
	if !(wet.WaterMM > dry.WaterMM) {
		t.Fatalf("rain must raise wetness: %v vs %v", wet.WaterMM, dry.WaterMM)
	}
	// Drying: sun, wind and warmth all dry faster.
	dryRate := func(w Weather, el float64) float64 {
		s := surface{WaterMM: interceptMM}
		s.step(&w, el, 600)
		return interceptMM - s.WaterMM
	}
	calm := Weather{TempC: 15, RH: 0.6, WindMS: 1, Cloud: 0.2}
	windy, warm := calm, calm
	windy.WindMS = 8
	warm.TempC = 25
	if !(dryRate(windy, 0.5) > dryRate(calm, 0.5) && dryRate(warm, 0.5) > dryRate(calm, 0.5) && dryRate(calm, 0.8) > dryRate(calm, -0.1)) {
		t.Fatal("drying must increase with wind, temperature and sun")
	}
	// Freezing + precipitation raises the snow pack; above freezing it melts.
	cold := Weather{TempC: -5, DewC: -6, RH: 0.9, Cloud: 1, PrecipMMH: 1.5, SnowFrac: 1}
	var s surface
	prev := 0.0
	for i := 0; i < 60; i++ {
		s.step(&cold, 0.2, gridS)
		if s.DepthM <= prev {
			t.Fatalf("snow depth did not grow: %v -> %v", prev, s.DepthM)
		}
		prev = s.DepthM
	}
	if math.Abs(s.SWEMM-1.5) > 1e-9 || s.DepthM < 0.01 || s.DepthM > 0.015 {
		t.Fatalf("1.5 mm w.e. of fresh snow should be ~1.5 cm: swe %v depth %v", s.SWEMM, s.DepthM)
	}
	thaw := Weather{TempC: 6, RH: 0.8, Cloud: 0.5, WindMS: 2}
	for i := 0; i < 24*60; i++ {
		before := s.SWEMM
		s.step(&thaw, 0.4, gridS)
		if s.SWEMM > before {
			t.Fatal("melting snow pack grew")
		}
	}
	if s.SWEMM != 0 || s.DepthM != 0 {
		t.Fatalf("1.5 mm of snow should melt within a day at +6 C (degree-day): %+v", s)
	}
}

func TestOverrideBehaviour(t *testing.T) {
	m := New(testCfg(5), 0)
	natural := New(testCfg(5), 0)
	t0 := 0.5 * DayS
	advanceTo(m, 0, t0, 60)
	advanceTo(natural, 0, t0, 60)
	if err := m.Control([]byte(`{"weather":"storm"}`)); err != nil {
		t.Fatal(err)
	}
	half := m.WeatherAt(t0 + BlendS/2)
	full := m.WeatherAt(t0 + BlendS)
	nat := natural.WeatherAt(t0 + BlendS/2)
	if math.Abs(half.PrecipMMH-(nat.PrecipMMH+18)/2) > 1e-9 {
		t.Fatalf("half-way blend: %v (natural %v)", half.PrecipMMH, nat.PrecipMMH)
	}
	if full.Cloud != 1 || full.PrecipMMH != 18 || full.Storm != 1 || full.WindMS != 13 {
		t.Fatalf("storm preset not reached after BlendS: %+v", full)
	}
	advanceTo(m, t0, t0+BlendS, 1)
	st := m.State(t0 + BlendS)
	if st.Rain < 0.99 || st.CloudCover != 1 {
		t.Fatalf("storm state %+v", st)
	}
	// Switching presets moves parameters at a bounded rate (no jump).
	tc := t0 + BlendS
	if err := m.Control([]byte(`{"weather":"clear"}`)); err != nil {
		t.Fatal(err)
	}
	if a, b := m.WeatherAt(tc), m.WeatherAt(tc+1); math.Abs(a.Cloud-b.Cloud) > 1.0/BlendS+1e-9 {
		t.Fatalf("preset switch jumps: %v -> %v", a.Cloud, b.Cloud)
	}
	if w := m.WeatherAt(tc + BlendS); w.Cloud != 0.05 || w.PrecipMMH != 0 {
		t.Fatalf("clear preset not reached: %+v", w)
	}
	// Release: natural weather is back after BlendS (bit-identical).
	advanceTo(m, tc, tc+BlendS, 30)
	if err := m.Control([]byte(`{"weather":"auto"}`)); err != nil {
		t.Fatal(err)
	}
	tr := tc + 2*BlendS
	if a, b := m.WeatherAt(tr), natural.WeatherAt(tr); a != b {
		t.Fatalf("released override still active:\n%+v\n%+v", a, b)
	}
	// null releases too; snow preset forces sub-freezing snowfall even in summer.
	if err := m.Control([]byte(`{"weather":"snow"}`)); err != nil {
		t.Fatal(err)
	}
	if w := m.WeatherAt(tr + BlendS); w.TempC > -3+1e-9 || w.SnowFrac != 1 || w.PrecipMMH != 2.5 {
		t.Fatalf("snow preset: %+v", w)
	}
	if err := m.Control([]byte(`{"weather":null}`)); err != nil {
		t.Fatal(err)
	}
	if m.ov.Preset != "" {
		t.Fatal("null did not release")
	}
	if err := m.Control([]byte(`{"weather":"hail"}`)); err == nil || !strings.Contains(err.Error(), "hail") {
		t.Fatalf("unknown preset accepted: %v", err)
	}
	for _, p := range PresetNames() {
		if err := m.Control([]byte(`{"weather":"` + p + `"}`)); err != nil {
			t.Fatalf("preset %s: %v", p, err)
		}
	}
}

func TestRainPresetRainsInWinter(t *testing.T) {
	cfg := testCfg(2)
	cfg.Climate = 0.2 // cold
	m := New(cfg, 0)
	if err := m.Control([]byte(`{"set_day_of_year":15,"weather":"rain"}`)); err != nil {
		t.Fatal(err)
	}
	advanceTo(m, 0, BlendS, 10)
	st := m.State(BlendS)
	if st.Rain < 0.35 || st.Snow != 0 || st.TemperatureC < 3-1e-4 {
		t.Fatalf("rain preset in winter: %+v", st)
	}
}

func TestCalendarControls(t *testing.T) {
	m := New(testCfg(1), 0)
	st := m.State(0)
	if math.Abs(float64(st.DayOfYear)-(StartDayOfYear+StartHour/24)) > 1e-4 || math.Abs(float64(st.TimeOfDayH)-StartHour) > 1e-4 {
		t.Fatalf("start calendar %v %v", st.DayOfYear, st.TimeOfDayH)
	}
	advanceTo(m, 0, 5000, 100)
	if err := m.Control([]byte(`{"set_time_of_day_h":21.5}`)); err != nil {
		t.Fatal(err)
	}
	d, h := m.Calendar(5000)
	if math.Abs(h-21.5) > 1e-9 || math.Floor(d) != StartDayOfYear {
		t.Fatalf("set_time_of_day_h: day %v hour %v", d, h)
	}
	if err := m.Control([]byte(`{"set_day_of_year":355}`)); err != nil {
		t.Fatal(err)
	}
	d, h = m.Calendar(5000)
	if math.Floor(d) != 355 || math.Abs(h-21.5) > 1e-9 {
		t.Fatalf("set_day_of_year: day %v hour %v", d, h)
	}
	// Winter night at 49N: the sun is below the horizon.
	if s := m.State(5000); s.SunDir[1] >= 0 {
		t.Fatalf("sun up on a December night: %v", s.SunDir)
	}
	// Time keeps running from the new calendar position.
	d2, h2 := m.Calendar(5000 + 3*3600)
	if math.Abs(h2-0.5) > 1e-9 || math.Floor(d2) != 356 {
		t.Fatalf("calendar after 3 h: %v %v", d2, h2)
	}
	for _, bad := range []string{`{"set_time_of_day_h":24}`, `{"set_day_of_year":-1}`, `{"time_scale":-2}`, `{"time_scale":1e9}`, `not json`} {
		if err := m.Control([]byte(bad)); err == nil {
			t.Errorf("%s accepted", bad)
		}
	}
	if err := m.Control([]byte(`{"time_scale":120,"paused":true}`)); err != nil || m.TimeScale() != 120 || !m.Paused() {
		t.Fatalf("time_scale/paused: %v %v %v", err, m.TimeScale(), m.Paused())
	}
}

func TestPushCadence(t *testing.T) {
	for _, scale := range []float64{1, 60, 1e4} {
		m := New(testCfg(4), 0)
		if err := m.Control([]byte(`{"time_scale":` + ftoa(scale) + `}`)); err != nil {
			t.Fatal(err)
		}
		if _, push := m.Advance(0, 0); !push {
			t.Fatal("control change must push")
		}
		pushes, strikes := 0, 0
		simT := 0.0
		for i := 0; i < 600; i++ { // 10 s of real time at 60 fps
			dt := scale / 60
			simT += dt
			st, push := m.Advance(simT, dt)
			if push {
				pushes++
				if st.Lightning > 0 {
					strikes++
				}
			}
		}
		if pushes-strikes < 38 || pushes-strikes > 41 {
			t.Errorf("scale %v: %d regular pushes in 10 s real time, want ~40 (4 Hz)", scale, pushes-strikes)
		}
	}
	// Time scale 0: the state cannot change, nothing is pushed.
	m := New(testCfg(4), 0)
	_ = m.Control([]byte(`{"time_scale":0}`))
	m.Advance(0, 0)
	for i := 0; i < 100; i++ {
		if _, push := m.Advance(0, 0); push {
			t.Fatal("pushed without change")
		}
	}
}

func ftoa(v float64) string { return strconv.FormatFloat(v, 'g', -1, 64) }

func TestLightning(t *testing.T) {
	m := New(testCfg(9), 0)
	_ = m.Control([]byte(`{"weather":"storm"}`))
	var all []float64
	m.Strikes(BlendS, BlendS+600, func(tt, km float64) {
		if km < 0.2 || km > strikeMaxKm {
			t.Fatalf("strike distance %v", km)
		}
		all = append(all, tt)
	})
	// ~7 per minute at full intensity
	if len(all) < 30 || len(all) > 110 {
		t.Fatalf("%d strikes in 10 min of full storm", len(all))
	}
	var split []float64
	for a := BlendS; a < BlendS+600; a += 37 {
		m.Strikes(a, math.Min(a+37, BlendS+600), func(tt, _ float64) { split = append(split, tt) })
	}
	if !reflect.DeepEqual(all, split) {
		t.Fatalf("strikes depend on interval splitting: %d vs %d", len(all), len(split))
	}
	// Advance reports them, and clear weather has none.
	seen := false
	for tt := 1.0; tt <= 600; tt++ {
		if st, push := m.Advance(BlendS+tt, 1); push && st.Lightning > 0 {
			seen = true
		}
	}
	if !seen {
		t.Fatal("no lightning reported through Advance")
	}
	_ = m.Control([]byte(`{"weather":"clear"}`))
	n := 0
	m.Strikes(BlendS+600+2*BlendS, BlendS+600+2*BlendS+3600, func(float64, float64) { n++ })
	if n != 0 {
		t.Fatalf("%d strikes in clear weather", n)
	}
}

func TestSmoothnessBounds(t *testing.T) {
	m := New(testCfg(13), 0)
	r := rand.New(rand.NewPCG(13, 13))
	windows := 150
	if raceEnabled {
		windows = 20
	}
	// Per-second rate limits for consecutive states (1 s apart).
	limits := map[string]float64{"temp": 0.05, "cloud": 0.008, "rain": 0.02, "snow": 0.02, "fog": 0.005, "hum": 0.002, "wet": 0.01, "depth": 0.0005, "wind": 4, "sun": 0.0003}
	worst := map[string]float64{}
	// Windows at random times plus the window around the strongest natural
	// thunderstorm of the first 120 days (the fastest-changing weather).
	probe := New(testCfg(13), 0)
	stormT, stormMax := 0.0, 0.0
	for tt := 0.0; tt < 120*DayS; tt += 600 {
		if s := probe.WeatherAt(tt).Storm; s > stormMax {
			stormT, stormMax = tt, s
		}
	}
	if stormMax < 0.5 {
		t.Fatalf("no thunderstorm found (max %v)", stormMax)
	}
	var starts []float64
	for k := -15; k <= 5; k++ {
		starts = append(starts, stormT+float64(k)*120)
	}
	start := 0.0
	for w := 0; w < windows; w++ {
		start += r.Float64() * 2 * DayS
		starts = append(starts, start)
	}
	slices.Sort(starts)
	for _, start := range starts {
		if start < m.lastT {
			start = m.lastT
		}
		advanceTo(m, m.lastT, start, 600)
		prev := m.State(start)
		for i := 1; i <= 120; i++ {
			tt := start + float64(i)
			cur, _ := m.Advance(tt, 1)
			checkSane(t, cur)
			d := map[string]float64{
				"temp": absd(cur.TemperatureC, prev.TemperatureC), "cloud": absd(cur.CloudCover, prev.CloudCover),
				"rain": absd(cur.Rain, prev.Rain), "snow": absd(cur.Snow, prev.Snow), "fog": absd(cur.Fog, prev.Fog),
				"hum": absd(cur.Humidity, prev.Humidity), "wet": absd(cur.Wetness, prev.Wetness),
				"depth": absd(cur.SnowDepthM, prev.SnowDepthM),
				"wind":  math.Hypot(float64(cur.Wind[0]-prev.Wind[0]), float64(cur.Wind[2]-prev.Wind[2])),
				"sun":   math.Hypot(math.Hypot(float64(cur.SunDir[0]-prev.SunDir[0]), float64(cur.SunDir[1]-prev.SunDir[1])), float64(cur.SunDir[2]-prev.SunDir[2])),
			}
			for k, v := range d {
				worst[k] = math.Max(worst[k], v)
				if v > limits[k] {
					t.Fatalf("%s jumps by %v in 1 s at t=%v (limit %v)", k, v, tt, limits[k])
				}
			}
			prev = cur
		}
	}
	t.Logf("largest 1 s changes: %v", worst)
}

func absd(a, b float32) float64 { return math.Abs(float64(a) - float64(b)) }

func TestYearFastForward(t *testing.T) {
	// One simulated year at 10^4x with 60 fps ticks (fewer, larger ticks
	// under -race): no NaN, bounded values, calendar without drift, and the
	// same end state as a run with very different tick sizes.
	cfg := testCfg(21)
	cfg.Climate = 0.3 // snowy winter
	realDT := 1.0 / 60
	if raceEnabled {
		realDT = 1
	}
	const scale = 1e4
	m := New(cfg, 0)
	if err := m.Control([]byte(`{"time_scale":1e4}`)); err != nil {
		t.Fatal(err)
	}
	ticks := int(math.Round(YearS / (realDT * scale)))
	maxDepth, pushes := 0.0, 0
	for i := 1; i <= ticks; i++ {
		st, push := m.Advance(float64(i)*realDT*scale, realDT*scale)
		if push {
			pushes++
			checkSane(t, st)
		}
		maxDepth = math.Max(maxDepth, float64(st.SnowDepthM))
	}
	end := float64(ticks) * realDT * scale
	st := m.State(end)
	checkSane(t, st)
	d, h := m.Calendar(end)
	wantD := math.Mod(StartDayOfYear+StartHour/24+end/DayS, YearDays)
	if math.Abs(d-wantD) > 1e-6 || math.Abs(h-math.Mod(StartHour+end/3600, 24)) > 1e-6 {
		t.Fatalf("calendar drift: day %v (want %v), hour %v", d, wantD, h)
	}
	if maxDepth < 0.05 {
		t.Fatalf("no winter snow pack in a cold climate (max %v m)", maxDepth)
	}
	if want := min(ticks, int(float64(ticks)*realDT/PushIntervalS)); pushes < want*9/10 {
		t.Fatalf("%d pushes, want ~%d", pushes, want)
	}
	coarse := New(cfg, 0)
	advanceTo(coarse, 0, end, 5*DayS)
	if a, b := stateFields(st), stateFields(coarse.State(end)); !reflect.DeepEqual(a, b) {
		t.Fatalf("year end differs between tick sizes:\n%v\n%v", a, b)
	}
}

func TestHugeJumpIsBounded(t *testing.T) {
	m := New(testCfg(1), 0)
	st, _ := m.Advance(3600*1e6, 3600*1e6) // engine maximum: 1 h tick at 1e6x
	checkSane(t, st)
	if m.gridT < 3600*1e6-YearS-gridS {
		t.Fatal("catch-up not bounded")
	}
}

func TestPersistenceRoundTrip(t *testing.T) {
	cfg := testCfg(17)
	cfg.Climate = 0.25
	a := New(cfg, 0)
	_ = a.Control([]byte(`{"set_day_of_year":10}`))
	advanceTo(a, 0, 2*DayS, 300)
	_ = a.Control([]byte(`{"weather":"snow"}`))
	saveT := 2*DayS + 40 // mid-blend, between grid points
	advanceTo(a, 2*DayS, saveT, 7)
	blob, err := a.MarshalState()
	if err != nil {
		t.Fatal(err)
	}
	b := New(cfg, saveT)
	if err := b.RestoreState(blob); err != nil {
		t.Fatal(err)
	}
	if x, y := stateFields(a.State(saveT)), stateFields(b.State(saveT)); !reflect.DeepEqual(x, y) {
		t.Fatalf("restored state differs:\n%v\n%v", x, y)
	}
	advanceTo(a, saveT, saveT+DayS, 60)
	advanceTo(b, saveT, saveT+DayS, 999)
	if x, y := stateFields(a.State(saveT+DayS)), stateFields(b.State(saveT+DayS)); !reflect.DeepEqual(x, y) {
		t.Fatalf("restored model diverges:\n%v\n%v", x, y)
	}
	if a.State(saveT+DayS).SnowDepthM <= 0 {
		t.Fatal("snow override produced no snow pack")
	}
	for _, bad := range []string{`{`, `{"v":2}`, `{"v":1,"surface":{"water_mm":-1}}`, `{"v":1,"override":{"preset":"hail"}}`} {
		if err := New(cfg, saveT).RestoreState([]byte(bad)); err == nil {
			t.Errorf("accepted %s", bad)
		}
	}
}

func TestCalmComplexity(t *testing.T) {
	cfg := testCfg(1)
	cfg.EnvComplexity = 0
	m := New(cfg, 0)
	for i := 1; i < 100; i++ {
		w := m.WeatherAt(float64(i) * 3600)
		if w.PrecipMMH != 0 || w.Storm != 0 || w.Cloud > 0.1 {
			t.Fatalf("env_complexity 0 has weather: %+v", w)
		}
	}
}

// TestComplexityTiers: env_complexity selects the weather model: 0 calm,
// 1 synoptic only (fronts and rain, no convective storms, no lightning, no
// gusts), 2 full (default), 3-4 full with finer gust turbulence. Tiers 2
// and 3 share everything but the gusts.
func TestComplexityTiers(t *testing.T) {
	model := func(tier int) *Model {
		cfg := testCfg(11)
		cfg.Climate = 0.85 // warm and humid: frequent thunderstorms
		cfg.EnvComplexity = tier
		return New(cfg, 0)
	}
	m1, m2, m3, m4 := model(1), model(2), model(3), model(4)
	var storm2, rain1, gustDiff float64
	strikes1, strikes2 := 0, 0
	for i := 1; i < 24*120; i++ {
		ts := float64(i)*3600 + 1234
		w1, w2, w3, w4 := m1.WeatherAt(ts), m2.WeatherAt(ts), m3.WeatherAt(ts), m4.WeatherAt(ts)
		if w1.Storm != 0 || w1.GustMS != w1.WindMS || w1.GustDir != w1.WindDir {
			t.Fatalf("tier 1 has convection or gusts: %+v", w1)
		}
		rain1 += w1.PrecipMMH
		storm2 = max(storm2, w2.Storm)
		if w3 != w4 {
			t.Fatal("tiers 3 and 4 differ")
		}
		if w2.Cloud != w3.Cloud || w2.PrecipMMH != w3.PrecipMMH || w2.TempC != w3.TempC || w2.WindMS != w3.WindMS {
			t.Fatal("tier 3 changes more than the gusts")
		}
		gustDiff = max(gustDiff, math.Abs(w2.GustMS-w3.GustMS))
	}
	for h := 0; h < 24*120; h++ { // Strikes scans at most an hour per call
		m1.Strikes(float64(h)*3600, float64(h+1)*3600, func(_, _ float64) { strikes1++ })
		m2.Strikes(float64(h)*3600, float64(h+1)*3600, func(_, _ float64) { strikes2++ })
	}
	t.Logf("120 days: tier 1 rain sum %.0f mm, strikes %d; tier 2 max storm %.2f, strikes %d; max gust difference 2/3 %.2f m/s", rain1, strikes1, storm2, strikes2, gustDiff)
	if rain1 == 0 || strikes1 != 0 || storm2 == 0 || strikes2 == 0 || gustDiff == 0 {
		t.Fatal("tiers do not differ as specified")
	}
	if def := New(testCfg(11), 0); testCfg(11).EnvComplexity != 2 || def.WeatherAt(5000) != New(testCfg(11), 0).WeatherAt(5000) {
		t.Fatal("default tier")
	}
}

func TestFactoryRejectsInvalidConfig(t *testing.T) {
	cfg := testCfg(1)
	cfg.Climate = 2
	if _, err := Factory(t.Context(), cfg, 0); err == nil {
		t.Fatal("invalid config accepted")
	}
	if m, err := Factory(t.Context(), testCfg(1), 10); err != nil || m.lastT != 10 {
		t.Fatal(err)
	}
}
