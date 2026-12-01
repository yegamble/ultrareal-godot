package wiring

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"testing"
	"time"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/store"
)

// BenchmarkFlythroughCoreCPU replays the client side of the
// suburb_flythrough bench scenario against the real engine (all
// components, 7 generation workers): per 60 Hz frame one SetViewer and one
// Tick, the viewer flying laps of a 700 m square at 40 m/s with a 384 m
// load radius (Low preset), frames paced in real time by a consumer that
// drains every pushed frame. cpu-us/frame is the process CPU (all threads,
// getrusage) per frame and core-% the share of one core, the quantity the
// pprof capture of the scenario measured (8.8 % of one core at Low). The
// world is streamed in before the timer starts. One op = one frame.
//
// speed=40 is the scenario (edge chunks keep arriving); speed=0.5 drifts
// within one chunk, so no generation is needed and what remains is the
// per-frame cost of an idle core (viewer refresh, population tick, pool).
func BenchmarkFlythroughCoreCPU(b *testing.B) {
	for _, sp := range []float64{40, 0.5} {
		b.Run(fmt.Sprintf("speed=%g", sp), func(b *testing.B) { benchFlythrough(b, sp) })
	}
}

func benchFlythrough(b *testing.B, speed float64) {
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 7, CoreVersion: "bench"}, store.Options{})
	e := sim.New(opts)
	defer e.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	got := make(chan proto.Message, 16)
	go func() { // consumer: drains everything, forwards replies
		for {
			f, err := e.Next(ctx)
			if err != nil {
				return
			}
			if fr, _, err := proto.ParseFrame(f); err == nil && fr.Req != 0 {
				if m, err := proto.Decode(fr); err == nil {
					got <- m
				}
			}
			e.Recycle(f)
		}
	}()
	req := uint32(0)
	send := func(m proto.Message) {
		req++
		e.Handle(proto.AppendMessage(nil, req, m))
	}
	send(&proto.OpenWorld{Mode: proto.OpenCreate, ConfigJSON: suburbCfg(0)})
	if wi := (<-got).(*proto.WorldInfo); !wi.OK {
		b.Fatal(wi.Error)
	}
	const side, hz, radius = 700.0, 60.0, 384.0
	pos := func(i int) (x, z float64) { // laps of the square around the centre
		d := math.Mod(float64(i)*speed/hz, 4*side)
		h := side / 2
		switch {
		case d < side:
			return -h + d, -h
		case d < 2*side:
			return h, -h + d - side
		case d < 3*side:
			return h - (d - 2*side), h
		default:
			return -h, h - (d - 3*side)
		}
	}
	viewer := func(i int) {
		x, z := pos(i)
		send(&proto.SetViewer{Pos: [3]float64{x, 30, z}, LoadRadiusM: radius, DetailRadius: 64})
		send(&proto.Tick{DT: 1 / hz})
	}
	idle := func() {
		for {
			send(&proto.GetStats{})
			var st struct {
				Queue   int `json:"queue_depth"`
				Running int `json:"jobs_running"`
			}
			if err := json.Unmarshal([]byte((<-got).(*proto.Stats).JSON), &st); err != nil {
				b.Fatal(err)
			}
			if st.Queue == 0 && st.Running == 0 {
				return
			}
			time.Sleep(20 * time.Millisecond)
		}
	}
	viewer(0)
	idle()
	frame := time.Second / hz
	b.ResetTimer()
	cpu0, t0 := processCPU(), time.Now()
	for i := 0; i < b.N; i++ {
		viewer(i)
		time.Sleep(time.Until(t0.Add(time.Duration(i+1) * frame)))
	}
	cpu, wall := processCPU()-cpu0, time.Since(t0)
	b.StopTimer()
	b.ReportMetric(float64(cpu.Microseconds())/float64(b.N), "cpu-us/frame")
	b.ReportMetric(100*cpu.Seconds()/wall.Seconds(), "core-%")
}
