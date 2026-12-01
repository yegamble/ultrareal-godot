package env

import "testing"

// BenchmarkAdvance is one engine tick at 60 fps and time scale 1 (weather,
// surface partial step, sun, lightning scan; a push every 15th tick).
func BenchmarkAdvance(b *testing.B) {
	m := New(testCfg(1), 0)
	b.ReportAllocs()
	t := 0.0
	for b.Loop() {
		t += 1.0 / 60
		m.Advance(t, 1.0/60)
	}
}

// BenchmarkAdvanceFast is one tick at 10^4x (167 sim seconds per tick:
// ~3 surface grid steps and 167 lightning slots).
func BenchmarkAdvanceFast(b *testing.B) {
	m := New(testCfg(1), 0)
	_ = m.Control([]byte(`{"time_scale":1e4}`))
	b.ReportAllocs()
	t := 0.0
	for b.Loop() {
		t += 1e4 / 60
		m.Advance(t, 1e4/60)
	}
}

// BenchmarkWeatherAt is one evaluation of the natural weather process
// including gusts.
func BenchmarkWeatherAt(b *testing.B) {
	m := New(testCfg(1), 0)
	b.ReportAllocs()
	t := 0.0
	for b.Loop() {
		t += 13.7
		_ = m.WeatherAt(t)
	}
}

// BenchmarkSimulatedDay integrates one day of surface state (1440 grid steps).
func BenchmarkSimulatedDay(b *testing.B) {
	m := New(testCfg(1), 0)
	b.ReportAllocs()
	t := 0.0
	for b.Loop() {
		t += DayS
		m.integrate(t)
	}
}

// BenchmarkNew includes the 60-day surface spin-up of a new world.
func BenchmarkNew(b *testing.B) {
	cfg := testCfg(1)
	b.ReportAllocs()
	for b.Loop() {
		_ = New(cfg, 0)
	}
}
