package region

import (
	"context"
	"errors"
	"reflect"
	"sync"
	"testing"

	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

func wantFailure(t *testing.T, result Selection, got, want error) {
	t.Helper()
	if result != (Selection{}) || !errors.Is(got, want) {
		t.Fatalf("want empty selection and %v, got %d alternatives and %v", want, result.Count, got)
	}
}

func TestUnsupported(t *testing.T) {
	sel, err := Select(t.Context(), nil)
	wantFailure(t, sel, err, ErrUnsupported)
	for _, in := range []struct{ size, radius float64 }{{0, 0}, {4095, 0}, {4096, world.EarthRadiusM}} {
		cfg := world.DefaultConfig("region", 7)
		cfg.SizeM, cfg.PlanetRadiusM = in.size, in.radius
		g, err := terrain.New(cfg, terrain.Options{})
		if err != nil {
			t.Fatal(err)
		}
		sel, err := Select(t.Context(), g)
		wantFailure(t, sel, err, ErrUnsupported)
	}
}

// Cancel on a chosen poll, without a timer or a scheduling assumption.
type cancelAfter struct {
	context.Context
	cancel    context.CancelFunc
	remaining int
}

func (c *cancelAfter) Err() error {
	c.remaining--
	if c.remaining == 0 {
		c.cancel()
	}
	return c.Context.Err()
}

func TestCancellation(t *testing.T) {
	g := fixture(t, 7, terrain.Options{})
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	sel, err := Select(ctx, g)
	wantFailure(t, sel, err, context.Canceled)
	if g.RegionStats().Computed != 0 {
		t.Fatal("started erosion despite cancellation")
	}
	ctx, cancel = context.WithCancel(t.Context())
	defer cancel()
	_, err = survey(&cancelAfter{ctx, cancel, 5}, g, make([]terrain.Sample, side*side))
	if !errors.Is(err, context.Canceled) {
		t.Errorf("survey failed to cancel: %v", err)
	}
	ctx, cancel = context.WithCancel(t.Context())
	defer cancel()
	// Three list polls and one successful triple precede cancellation.
	lists := [3][]Site{{{Role: Coast}}, {{Role: Fields, XM: 832}, {Role: Fields, XM: 1152}}, {{Role: Hills, ZM: 1024, HeightMM: 36000}}}
	sel, err = rank(&cancelAfter{ctx, cancel, 5}, 7, lists)
	wantFailure(t, sel, err, context.Canceled)
}

func TestThin(t *testing.T) {
	// The winner at x=-256 excludes the better-than-origin x=-1, but
	// accepts the origin, exactly 256 m away. The tied row sorts by X.
	list := []Site{{XM: -1, Penalty: 1}, {Penalty: 2}, {XM: -256}, {XM: -512, ZM: -64}}
	for i := range 25 {
		list = append(list, Site{XM: int64(i+1) * 256, Penalty: 2})
	}
	got := thin(list)
	if len(got) != 24 || got[0].ZM != -64 || got[1].XM != -256 || got[2].XM != 0 || got[23].XM != 21*256 {
		t.Fatalf("incorrect candidate thinning or order: %v", got)
	}
}

func TestRank(t *testing.T) {
	lists := [3][]Site{{{Role: Coast}}, {}, {{Role: Hills, XM: 1024, HeightMM: 36000}}}
	for i := range 4 {
		if i == 0 || i == 3 {
			sel, err := rank(t.Context(), 7, lists)
			wantFailure(t, sel, err, ErrNoTriple)
		}
		lists[1] = append(lists[1], Site{Role: Fields, ZM: 64 + 256*int64(i), Penalty: int64(i)})
	}
	sel, err := rank(t.Context(), 7, lists)
	if err != nil || sel.Count != 1 || sel.Alternatives[0].Sites[1].ZM != 832 {
		t.Fatalf("missed fourth viable candidate: %d alternatives, %v", sel.Count, err)
	}
	// A duplicate input forces a repeated identifier through the collision guard.
	lists[0] = append(lists[0], lists[0][0])
	sel, err = rank(t.Context(), 7, lists)
	wantFailure(t, sel, err, ErrIDCollision)
}

func TestTripleLimits(t *testing.T) {
	coast, fields := Site{}, Site{XM: 768, HeightMM: 20000}
	hills := Site{XM: 3072, HeightMM: 36000}
	if alt, ok := triple(coast, fields, hills); !ok || alt.Penalty != 96 {
		t.Fatalf("inclusive separation or relative height failed: %+v", alt)
	}
	for _, h := range []Site{{XM: 3073, HeightMM: 36000}, {XM: 1535, HeightMM: 36000}, {XM: 3072, HeightMM: 35999}} {
		if _, ok := triple(coast, fields, h); ok {
			t.Errorf("accepted invalid hill %+v", h)
		}
	}
	// Both remainders count before the final division.
	alt, ok := triple(coast, Site{XM: 784}, Site{ZM: 784, HeightMM: 36000})
	if !ok || alt.Penalty != 49 {
		t.Fatalf("expected cost 49, got %d", alt.Penalty)
	}
}

func TestTripleTies(t *testing.T) {
	var sel Selection
	for i := 8; i >= 0; i-- {
		sel.offer(Alternative{Sites: [3]Site{
			{ID: world.EntityID(1 + i/4)}, {ID: world.EntityID(1 + i/2%2)}, {ID: world.EntityID(1 + i%2)},
		}})
	}
	if sel.Count != 8 {
		t.Fatalf("expected 8 results, got %d", sel.Count)
	}
	for i, a := range sel.Alternatives {
		got := [3]world.EntityID{a.Sites[0].ID, a.Sites[1].ID, a.Sites[2].ID}
		if got != [3]world.EntityID{world.EntityID(1 + i/4), world.EntityID(1 + i/2%2), world.EntityID(1 + i%2)} {
			t.Errorf("unexpected rank %d: %v", i, got)
		}
	}
}

func TestConcurrentSelect(t *testing.T) {
	// Reduced erosion for shared-cache race stress only.
	g := fixture(t, 7, terrain.Options{RegionCellM: 64, ErosionIterations: 1})
	var wg sync.WaitGroup
	var out [4]Selection
	for i := range out {
		wg.Go(func() {
			var err error
			out[i], err = Select(t.Context(), g)
			if err != nil {
				t.Error(err)
			}
		})
	}
	wg.Wait()
	for i := 1; i < len(out); i++ {
		if out[i] != out[0] {
			t.Fatalf("concurrent selection %d differs", i)
		}
	}
	out[0].Alternatives[0].Sites[0].ID = 0
	again, err := Select(t.Context(), g)
	if err != nil || again != out[1] || again == out[0] {
		t.Fatalf("previous result did not remain independent: %v", err)
	}
	size := reflect.TypeOf(again).Size()
	t.Logf("selection retains %d bytes", size)
	if size > 64*1024 {
		t.Fatal("retained result exceeds 64 KiB")
	}
}
