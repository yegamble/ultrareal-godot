package region

import (
	"math"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// checkWinners checks the public result against raw terrain, without the
// selector's preprocessed grid, disc offsets, costs or comparison functions.
func checkWinners(t *testing.T, seedValue uint64, g *terrain.Generator, samples []terrain.Sample, sel Selection) {
	t.Helper()
	if len(samples) != 257*257 || sel.Count < 1 || sel.Count > 8 {
		t.Fatalf("seed %d: %d samples, %d alternatives", seedValue, len(samples), sel.Count)
	}
	regionID := seed.ID(seedValue, seed.Regions, 1, 0, 0)
	if sel.RegionID != regionID || regionID == 0 || regionID&world.RuntimeIDBit != 0 {
		t.Fatalf("seed %d: invalid region ID %d, expected %d", seedValue, sel.RegionID, regionID)
	}
	land := oracleLand(g, samples)
	seen := map[world.EntityID]Site{regionID: {}}
	var prev [3]world.EntityID
	for rank, alt := range sel.Alternatives[:sel.Count] {
		var ids [3]world.EntityID
		var distances []int64
		var cost int64
		for i, site := range alt.Sites {
			x, z := site.XM, site.ZM
			if x < -1792 || x > 1792 || z < -1792 || z > 1792 || x%64 != 0 || z%64 != 0 {
				t.Fatalf("seed %d: off lattice (%d,%d)", seedValue, x, z)
			}
			center := int((z+2048)/16*257 + (x+2048)/16)
			if !slices.Contains(land, center) {
				t.Fatalf("seed %d: (%d,%d) outside largest accessible component", seedValue, x, z)
			}
			want := oracleDisc(t, g, samples, center, Role(i+1))
			want.ID = seed.ID(seedValue, seed.Settlements, 1, int64(regionID), int64(i+1), x, z)
			if site != want || site.ID == 0 || site.ID&world.RuntimeIDBit != 0 {
				t.Fatalf("seed %d rank %d: got %+v, expected %+v", seedValue, rank, site, want)
			}
			if prior, ok := seen[site.ID]; ok && prior != site {
				t.Fatalf("seed %d: ID collision %+v and %+v", seedValue, prior, site)
			}
			seen[site.ID], ids[i] = site, site.ID
			cost += want.Penalty
			for _, other := range alt.Sites[:i] {
				d := math.Hypot(float64(x-other.XM), float64(z-other.ZM))
				if d < 768 || d > 3072 {
					t.Fatalf("seed %d: sites %d and %d separated by %g m", seedValue, site.ID, other.ID, d)
				}
				distances = append(distances, int64(math.Round(d)))
			}
		}
		slices.Sort(distances)
		cost += (distances[0] + distances[1]) / 32
		if alt.Penalty != cost || alt.Sites[2].HeightMM-alt.Sites[1].HeightMM < 16000 {
			t.Fatalf("seed %d rank %d: invalid triple %+v, expected cost %d", seedValue, rank, alt, cost)
		}
		if rank > 0 {
			last := sel.Alternatives[rank-1].Penalty
			if cost < last || (cost == last && slices.Compare(prev[:], ids[:]) >= 0) {
				t.Fatalf("seed %d rank %d: duplicate or unsorted triple %v", seedValue, rank, ids)
			}
		}
		prev = ids
	}
}

// Scan in row-major order and retain the first largest qualifying flood fill.
func oracleLand(g *terrain.Generator, samples []terrain.Sample) []int {
	const n = 257
	free := make([]bool, len(samples))
	for i := range samples {
		if i%n == 0 || i%n == n-1 || i/n == 0 || i/n == n-1 {
			continue
		}
		free[i] = true
		for _, row := range []int{i - n, i, i + n} {
			for _, s := range samples[row-1 : row+2] {
				if g.Wet(s) {
					free[i] = false
				}
			}
		}
	}
	var best []int
	for i, open := range free {
		if !open {
			continue
		}
		free[i] = false
		group := []int{i}
		reachesRing := false
		for head := 0; head < len(group); head++ {
			j := group[head]
			if j%n == 1 || j%n == n-2 || j/n == 1 || j/n == n-2 {
				reachesRing = true
			}
			for _, k := range []int{j - 1, j + 1, j - n, j + n} {
				if free[k] {
					group = append(group, k)
					free[k] = false
				}
			}
		}
		if reachesRing && len(group) > len(best) {
			best = group
		}
	}
	return best
}

func oracleDisc(t *testing.T, g *terrain.Generator, samples []terrain.Sample, center int, role Role) Site {
	t.Helper()
	mm := func(i int) int64 { return int64(math.Round(samples[i].Height * 1000)) }
	x, z := int64(center%257)*16-2048, int64(center/257)*16-2048
	r := [...]int64{192, 144, 176}[role-1]
	site := Site{Role: role, XM: x, ZM: z, RadiusM: r, HeightMM: mm(center), SeaDistanceSquaredM: 400 * 400}
	var slopes, moisture, gentle int64
	for i, s := range samples {
		dx, dz := int64(i%257)*16-2048-x, int64(i/257)*16-2048-z
		d2 := dx*dx + dz*dz
		if d2 > 400*400 {
			continue
		}
		if s.WaterKind == proto.WaterSea && s.Water > s.Height {
			site.SeaDistanceSquaredM = min(site.SeaDistanceSquaredM, d2)
		}
		if d2 > r*r {
			continue
		}
		site.Total++
		if g.Wet(s) {
			if d2 < 96*96 {
				t.Fatalf("(%d,%d): wet sample %d within setback", x, z, i)
			}
			continue
		}
		site.Dry++
		// Compare against the exact half-step in square millimetres.
		// Hypot alone can put an exact tie just below the threshold.
		dxMM, dzMM := mm(i+1)-mm(i-1), mm(i+257)-mm(i-257)
		slope := int64(math.Hypot(float64(dxMM), float64(dzMM)) / 32)
		midpoint := 32*slope + 16
		if dxMM*dxMM+dzMM*dzMM >= midpoint*midpoint {
			slope++
		}
		if slope < 100 {
			gentle++
		}
		slopes += slope
		moisture += int64(math.Round(s.Moisture * 1000))
	}
	if 100*site.Dry < 85*site.Total || 100*gentle < 70*site.Dry {
		t.Fatalf("(%d,%d): %d dry of %d, %d gentle", x, z, site.Dry, site.Total, gentle)
	}
	mean := func(sum, n int64) int64 { return int64(math.Round(float64(sum) / float64(n))) }
	grade, m := mean(slopes, site.Dry), mean(moisture, site.Dry)
	site.SlopePermille, site.MoisturePermille = grade, m
	wet := mean(1000*(site.Total-site.Dry), site.Total)
	abs := func(v int64) int64 { return max(v, -v) }
	var eligible bool
	switch role {
	case Coast:
		eligible = site.HeightMM >= 2000 && site.HeightMM <= 12000 && site.SeaDistanceSquaredM <= 192*192
		distance := int64(math.Round(math.Sqrt(float64(site.SeaDistanceSquaredM))))
		site.Penalty = wet + 2*grade + abs(distance-144)
	case Fields:
		eligible = site.HeightMM <= 28000 && site.SeaDistanceSquaredM == 400*400 && grade <= 45 && m >= 470
		site.Penalty = wet + 3*grade + abs(m-550)
	case Hills:
		eligible = site.HeightMM >= 36000 && grade >= 45 && grade <= 90
		site.Penalty = wet + 2*abs(grade-60) + abs(m-450)
	}
	if !eligible {
		t.Fatalf("ineligible role for raw terrain %+v", site)
	}
	return site
}
