package sim

import (
	"encoding/json"
	"math"
	"runtime/metrics"

	"ultrareal/core/stream"
	"ultrareal/core/terrain"
)

// StatsReport is the JSON document returned by GetStats.
type StatsReport struct {
	WorldOpen bool    `json:"world_open"`
	SimTimeS  float64 `json:"sim_time_s"`

	stream.Stats

	OutboxControl int   `json:"outbox_control"`
	OutboxBulk    int   `json:"outbox_bulk"`
	FramesSent    int64 `json:"frames_sent"`
	BytesSent     int64 `json:"bytes_sent"`
	FramesIn      int64 `json:"frames_received"`
	BytesIn       int64 `json:"bytes_received"`
	FramesInvalid int64 `json:"frames_invalid"`

	Persistence    string  `json:"persistence"`
	Saves          int64   `json:"saves"`
	Autosaves      int64   `json:"autosaves"`
	SaveRequests   int64   `json:"save_requests"`       // SaveRequests pushed before an autosave (debris in flight)
	AutosaveNoAns  int64   `json:"autosave_unanswered"` // autosaves committed without the client's answer
	SaveErrors     int64   `json:"save_errors"`
	LastSaveBytes  int64   `json:"last_save_bytes"`
	LastSaveMs     float64 `json:"last_save_ms"`
	CorruptRecords int64   `json:"corrupt_records"`

	EventsApplied     int64 `json:"events_applied"`
	EventsUnhandled   int64 `json:"events_unhandled"`
	EventsInvalid     int64 `json:"events_invalid"`
	EventsNoop        int64 `json:"events_noop"`       // accepted, changed nothing (duplicates, late reports)
	ObstaclesInvalid  int64 `json:"obstacles_invalid"` // Obstacles entries dropped (non-finite, out of range, over the limit)
	ChunksInvalidated int64 `json:"chunks_invalidated"`

	Regions *terrain.CacheStats `json:"erosion_regions,omitempty"`

	PopulationStats

	Goroutines   uint64  `json:"goroutines"`
	HeapBytes    uint64  `json:"heap_bytes"`
	GCCycles     uint64  `json:"gc_cycles"`
	GCPauses     uint64  `json:"gc_pauses"`
	GCPauseTotal float64 `json:"gc_pause_total_s"` // estimated from the pause histogram
}

var metricNames = []string{
	"/sched/goroutines:goroutines",
	"/memory/classes/heap/objects:bytes",
	"/gc/cycles/total:gc-cycles",
	"/sched/pauses/total/gc:seconds",
}

// Stats returns the current statistics (also served by GetStats).
func (e *Engine) Stats() StatsReport {
	r := StatsReport{
		WorldOpen:         e.stats.worldOpen.Load(),
		SimTimeS:          math.Float64frombits(e.stats.simTimeBits.Load()),
		FramesIn:          e.stats.framesIn.Load(),
		BytesIn:           e.stats.bytesIn.Load(),
		FramesInvalid:     e.stats.framesInvalid.Load(),
		EventsApplied:     e.stats.eventsApplied.Load(),
		EventsUnhandled:   e.stats.eventsUnhandled.Load(),
		EventsInvalid:     e.stats.eventsInvalid.Load(),
		EventsNoop:        e.stats.eventsNoop.Load(),
		ObstaclesInvalid:  e.stats.obstaclesInvalid.Load(),
		ChunksInvalidated: e.stats.chunksInvalidated.Load(),
		Persistence:       e.stats.persistence.Load().(string),
		Saves:             e.stats.saves.Load(),
		Autosaves:         e.stats.autosaves.Load(),
		SaveRequests:      e.stats.saveRequests.Load(),
		AutosaveNoAns:     e.stats.saveUnanswered.Load(),
		SaveErrors:        e.stats.saveErrors.Load(),
		LastSaveBytes:     e.stats.lastSaveBytes.Load(),
		LastSaveMs:        float64(e.stats.lastSaveMicros.Load()) / 1000,
		CorruptRecords:    e.stats.corrupt.Load(),
	}
	if s := e.stats.streamer.Load(); s != nil {
		r.Stats = s.Stats()
	}
	if g := e.stats.gen.Load(); g != nil {
		rs := g.RegionStats()
		r.Regions = &rs
	}
	if p := e.stats.pop.Load(); p != nil {
		r.PopulationStats = p.p.Stats()
	}
	r.OutboxControl, r.OutboxBulk = e.out.Depth()
	r.FramesSent, r.BytesSent = e.out.Sent()

	samples := make([]metrics.Sample, len(metricNames))
	for i, n := range metricNames {
		samples[i].Name = n
	}
	metrics.Read(samples)
	for _, s := range samples {
		switch s.Value.Kind() {
		case metrics.KindUint64:
			v := s.Value.Uint64()
			switch s.Name {
			case metricNames[0]:
				r.Goroutines = v
			case metricNames[1]:
				r.HeapBytes = v
			case metricNames[2]:
				r.GCCycles = v
			}
		case metrics.KindFloat64Histogram:
			h := s.Value.Float64Histogram()
			for i, c := range h.Counts {
				if c == 0 {
					continue
				}
				lo, hi := h.Buckets[i], h.Buckets[i+1]
				mid := (lo + hi) / 2
				if math.IsInf(lo, -1) {
					mid = hi
				} else if math.IsInf(hi, 1) {
					mid = lo
				}
				r.GCPauses += c
				r.GCPauseTotal += float64(c) * mid
			}
		}
	}
	return r
}

func (e *Engine) statsJSON() string {
	b, err := json.Marshal(e.Stats())
	if err != nil {
		return `{"error":"stats encoding failed"}`
	}
	return string(b)
}
