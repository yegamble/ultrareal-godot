//go:build !race

package region

import (
	"fmt"
	"math"
	"reflect"
	"testing"

	"ultrareal/core/terrain"
)

func routeFixture(tb testing.TB, value uint64) (*terrain.Generator, [3]Point) {
	tb.Helper()
	g := fixture(tb, value, terrain.Options{})
	sel, err := Select(tb.Context(), g)
	if err != nil {
		tb.Fatal(err)
	}
	var sites [3]Point
	for i, s := range sel.Alternatives[0].Sites {
		sites[i] = Point{int(s.XM), int(s.ZM)}
	}
	return g, sites
}

func TestRouterProduction(t *testing.T) {
	for _, value := range []uint64{7, 42} {
		t.Run(fmt.Sprint(value), func(t *testing.T) {
			g, sites := routeFixture(t, value)
			r, err := NewRouter(t.Context(), g)
			if err != nil {
				t.Fatal(err)
			}
			net, err := r.Connect(t.Context(), sites)
			if err != nil {
				t.Fatalf("sites %v after %d expansions: %v", sites, r.Expansions(), err)
			}
			t.Logf("sites %v, outside %v, tree %d, links %v, outside %d mm, %d expansions",
				sites, net.Entry[0], net.TreeCostMM, net.LinkCostMM, net.EntryCostMM, r.Expansions())
			for _, path := range [][]Point{net.Entry, net.Links[0], net.Links[1]} {
				t.Logf("%v to %v, %d segments", path[0], path[len(path)-1], len(path)-1)
				for i, b := range path[1:] {
					a := path[i]
					ha, _, _ := r.Raw(a)
					hb, wet, ok := r.Raw(b)
					dx, dz := float64(b.X-a.X), float64(b.Z-a.Z)
					if wet || !ok || math.Abs(dx) > 8 || math.Abs(dz) > 8 || a == b ||
						math.Abs(ha-hb) > 0.12*math.Hypot(dx, dz) {
						t.Fatalf("invalid segment %v to %v", a, b)
					}
				}
			}
			attempts := r.search
			again, err := r.Connect(t.Context(), sites)
			if r.search != attempts+1 {
				t.Errorf("expected only the outside search to be repeated")
			}
			if err != nil || !reflect.DeepEqual(net, again) {
				t.Fatalf("changed on second attempt: %v", err)
			}
			net.Entry[0] = Point{}
			net.Links[0][0] = Point{}
			if again.Entry[0] == (Point{}) || again.Links[0][0] == (Point{}) {
				t.Fatal("shared path storage")
			}
		})
	}
}

// The terrain generator is warm. The refined survey, router allocation,
// searches and metre-spaced raw reserve checks are all timed.
func BenchmarkRouter(b *testing.B) {
	g, sites := routeFixture(b, 7)
	b.ReportAllocs()
	var total int
	for b.Loop() {
		r, err := NewRouter(b.Context(), g)
		if err != nil {
			b.Fatal(err)
		}
		if _, err := r.Connect(b.Context(), sites); err != nil {
			b.Fatal(err)
		}
		total += r.Expansions()
	}
	b.ReportMetric(float64(total)/float64(b.N), "expansions/op")
}
