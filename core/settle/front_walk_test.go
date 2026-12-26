package settle

import (
	"math"
	"testing"
)

func TestFrontWalk(t *testing.T) {
	total, walks, rear, triangles := 0, 0, 0, 0
	for _, p := range styleTestPlans() {
		for i := range p.drives {
			d := &p.drives[i]
			if !p.cfg.ConnectedRooms {
				if d.walk != nil {
					t.Fatal("classic plan gained paving")
				}
				continue
			}
			total++
			if d.walk == nil {
				continue
			}
			walks++
			l := p.lots[d.lot]
			b := p.buildings[l.Building]
			for _, pair := range d.walk {
				for _, corner := range pair {
					if !l.Box.Contains(corner, 0) {
						t.Fatal("walk outside parcel")
					}
				}
			}
			door := d.walk[1][0].Lerp(d.walk[1][1], 0.5)
			_, access := b.ParkingAccess(d.a, d.b, door)
			if len(access) < 2 {
				t.Fatal("missing access route")
			}
			if access[1].Dist(d.b) > 6 {
				rear++
			}
			for j := 1; j < len(access); j++ {
				for k := 0; k <= 50; k++ {
					q := access[j-1].Lerp(access[j], float64(k)/50)
					if !(d.walk.contains(q, 0.001) || d.box.Contains(q, 0.001)) || !p.Cleared(q.X, q.Z) {
						t.Fatalf("lot %d uncovered driver's route at %v", l.Index, q)
					}
				}
			}
			for _, pr := range p.props {
				if pr.Lot == l.Index && d.walk.contains(Vec2{pr.Pos[0], pr.Pos[2]}, propRadius(pr.Kind)) {
					t.Fatalf("prop %d blocks lot %d walk", pr.Kind, l.Index)
				}
			}
			var mb meshBuilder
			p.walkSlab(&mb, d)
			triangles += len(mb.m.Idx) / 3
			if len(mb.m.Pos) < 120 || (len(mb.m.Pos)-24)%48 != 0 {
				t.Fatal("walk lost a panel")
			}
			for j := 0; j < len(mb.m.Nrm)-24; j += 48 {
				if mb.m.Nrm[j+1] <= 0 || mb.m.Nrm[j+13] <= 0 {
					t.Fatal("inverted paving")
				}
				for k := j; k < j+24; k += 3 {
					v := mb.m.Pos[k : k+3]
					q := Vec2{float64(v[0]), float64(v[2])}
					ground := p.roadY(q, p.base(q.X, q.Z))
					want := ground + 0.035
					if d.box.Dist(q) < 0.0001 {
						want = math.Max(p.driveEdgeHeight(d, q), ground+0.018)
					}
					if math.Abs(float64(v[1])-want) > 0.0002 {
						t.Fatalf("walk off grade %v by %.2f", q, float64(v[1])-want)
					}
				}
			}
		}
	}
	if walks*10 < total*9 || rear == 0 {
		t.Fatal("insufficient walking routes")
	}
	t.Logf("%d/%d walks, %d around rear, %d triangles", walks, total, rear, triangles)
}

// Measure one walk appended to a warm chunk builder, independently of
// terrain generation, serialisation and allocation of the chunk's arrays.
func BenchmarkFrontWalk(b *testing.B) {
	cfg := testConfig(7)
	cfg.ConnectedRooms = true
	p := NewPlan(cfg, hills(7))
	var mb meshBuilder
	for i := range p.drives {
		p.walkSlab(&mb, &p.drives[i])
	}
	b.ReportAllocs()
	i := 0
	for b.Loop() {
		mb.m.Pos = mb.m.Pos[:0]
		mb.m.Nrm = mb.m.Nrm[:0]
		mb.m.Idx = mb.m.Idx[:0]
		for p.drives[i].walk == nil {
			i = (i + 1) % len(p.drives)
		}
		p.walkSlab(&mb, &p.drives[i])
		i = (i + 1) % len(p.drives)
	}
}
