package sim

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"sync"

	"ultrareal/core/proto"
	"ultrareal/core/region/geography"
	"ultrareal/core/terrain"
)

// OverviewProvider is optionally implemented by a Settlement to add roads
// and building footprints to Overview replies.
type OverviewProvider interface {
	// OverviewFeatures returns road centrelines touching the square
	// [x0, x0+size] x [z0, z0+size] and footprints of the buildings whose
	// origin lies in it, positions relative to (x0, z0). Safe for
	// concurrent use.
	OverviewFeatures(x0, z0, size float64) ([]proto.OverviewRoad, []proto.OverviewBuilding)
}

// Overview generation runs off the engine goroutine (one background job
// per request, at most overviewJobs at a time; more are refused) and the
// last overviewCache results are kept per world.
const (
	overviewJobs         = 2
	overviewCache        = 4
	overviewUnboundedM   = 4096
	overviewMaxSizeM     = 1 << 16
	overviewUnboundedMsg = "size_m 0 on an unbounded world: 4096 m around the settlement centre (or the origin)"
)

type overviewKey struct {
	x0, z0, size float64
	n            int
}

// overviews is a world's overview cache and job counter.
type overviews struct {
	mu      sync.Mutex
	running int
	cache   []overviewEntry // most recent last
	hits    int64
	built   int64
}

type overviewEntry struct {
	key overviewKey
	ov  *proto.Overview // immutable once cached
}

func (o *overviews) get(k overviewKey) *proto.Overview {
	o.mu.Lock()
	defer o.mu.Unlock()
	for i, e := range o.cache {
		if e.key == k {
			o.cache = append(append(o.cache[:i:i], o.cache[i+1:]...), e)
			o.hits++
			return e.ov
		}
	}
	return nil
}

func (o *overviews) put(k overviewKey, ov *proto.Overview) {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.built++
	if len(o.cache) == overviewCache {
		o.cache = append(o.cache[:0], o.cache[1:]...)
	}
	o.cache = append(o.cache, overviewEntry{k, ov})
}

// overviewRegion resolves a request to the sampled square.
func (w *worldState) overviewRegion(m *proto.GetOverview) (overviewKey, error) {
	size := float64(m.SizeM)
	x0, z0 := m.X0, m.Z0
	if math.IsNaN(size) || size < 0 || size > overviewMaxSizeM || math.IsNaN(x0) || math.IsNaN(z0) ||
		math.IsInf(x0, 0) || math.IsInf(z0, 0) || math.Abs(x0) > 1e9 || math.Abs(z0) > 1e9 {
		return overviewKey{}, fmt.Errorf("overview: invalid region x0=%v z0=%v size_m=%v", m.X0, m.Z0, m.SizeM)
	}
	if size == 0 {
		if w.cfg.SizeM > 0 {
			size = w.cfg.SizeM
			x0, z0 = -size/2, -size/2
		} else {
			size = overviewUnboundedM
			cx, cz := w.overviewCentre()
			x0, z0 = cx-size/2, cz-size/2
		}
	}
	n := int(m.N)
	switch {
	case n == 0:
		n = proto.OverviewDefaultN
	case n < 2:
		n = 2
	case n > proto.OverviewMaxN:
		n = proto.OverviewMaxN
	}
	return overviewKey{x0: x0, z0: z0, size: size, n: n}, nil
}

// overviewCentre is the settlement centre (spawn) or the origin.
func (w *worldState) overviewCentre() (float64, float64) {
	if w.settle != nil {
		return w.spawn[0], w.spawn[2]
	}
	return 0, 0
}

// getOverview answers GetOverview: from the cache, or by a background job
// that replies when done (other requests are processed meanwhile).
func (e *Engine) getOverview(req uint32, m *proto.GetOverview) {
	w := e.w
	fail := func(err error) {
		e.reply(req, &proto.Overview{Error: err.Error()})
	}
	if w == nil {
		fail(fmt.Errorf("overview: no world open"))
		return
	}
	k, err := w.overviewRegion(m)
	if err != nil {
		fail(err)
		return
	}
	if ov := w.ovw.get(k); ov != nil {
		e.reply(req, ov)
		return
	}
	w.ovw.mu.Lock()
	busy := w.ovw.running >= overviewJobs
	if !busy {
		w.ovw.running++
	}
	w.ovw.mu.Unlock()
	if busy {
		fail(fmt.Errorf("overview: %d overviews are being generated; retry later", overviewJobs))
		return
	}
	w.bg.Add(1)
	go func() { // owned by w: closeWorld cancels bgCtx and waits for bg
		defer w.bg.Done()
		ov, err := w.buildOverview(w.bgCtx, k)
		w.ovw.mu.Lock()
		w.ovw.running--
		w.ovw.mu.Unlock()
		if err != nil {
			if w.bgCtx.Err() != nil {
				return // world closed: nobody is waiting for this reply
			}
			fail(err)
			return
		}
		w.ovw.put(k, ov)
		e.reply(req, ov)
	}()
}

// buildOverview samples the generated terrain on the overview grid
// (batched), applies the settlement's grading and surface classes (the same
// modifier the TERRAIN tiles use; player terrain edits are not included)
// and adds roads and building footprints.
func (w *worldState) buildOverview(ctx context.Context, k overviewKey) (*proto.Overview, error) {
	n := k.n
	step := k.size / float64(n-1)
	samples := make([]terrain.Sample, n*n)
	samples, err := w.gen.SampleRect(ctx, terrain.Rect{X0: k.x0, Z0: k.z0, Step: step, NX: n, NZ: n}, samples)
	if err != nil {
		return nil, fmt.Errorf("overview: %w", err)
	}
	heights := make([]float64, n*n)
	surface := make([]uint8, n*n)
	for i := range samples {
		heights[i] = samples[i].Height
	}
	if mod := w.modifier(); mod != nil {
		mod.ModifyTerrain(terrain.Grid{X0: k.x0, Z0: k.z0, Step: step, N: n}, heights, surface)
	}
	ov := &proto.Overview{OK: true, X0: k.x0, Z0: k.z0, CellM: float32(step), N: uint16(n),
		Heights: make([]float32, n*n), Flags: make(proto.U8s, n*n),
		Roads: []proto.OverviewRoad{}, Buildings: []proto.OverviewBuilding{}}
	for i := range samples {
		ov.Heights[i] = float32(heights[i])
		f := surface[i] & 3
		if w.gen.Wet(samples[i]) {
			f |= 4
		}
		// Sample.Aridity is zero outside Highland Crossing. Keep the
		// original low three surface and water bits exact on every map.
		f |= uint8(samples[i].Aridity*31+0.5) << 3
		ov.Flags[i] = f
	}
	if p, ok := w.settle.(OverviewProvider); ok {
		ov.Roads, ov.Buildings = p.OverviewFeatures(k.x0, k.z0, k.size)
	}
	// Only the canonical whole-world request owns a planning layer. Reuse
	// the natural samples still in this background job, never graded heights.
	if geography.Supported(w.cfg) && k.n == geography.OverviewN &&
		k.size == w.cfg.SizeM && k.x0 == -k.size/2 && k.z0 == -k.size/2 {
		atlas, err := geography.FromOverview(ctx, w.gen, samples)
		if err != nil {
			return nil, fmt.Errorf("overview: %w", err)
		}
		data, err := json.Marshal(atlas)
		if err != nil {
			return nil, fmt.Errorf("overview geography: %w", err)
		}
		ov.GeographyJSON = string(data)
		if !proto.FitsStr(ov.GeographyJSON) {
			return nil, fmt.Errorf("overview geography exceeds wire limit (%d bytes)", len(data))
		}
	}
	return ov, ctx.Err()
}

// stopBackground cancels background jobs of w and waits for them.
func (w *worldState) stopBackground() {
	if w.bgCancel != nil {
		w.bgCancel()
	}
	w.bg.Wait()
}
