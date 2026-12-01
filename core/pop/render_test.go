package pop

import (
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"strconv"
	"testing"

	"ultrareal/core/settle"
)

// TestRender draws the walkway graph over the settlement surfaces
// (ULTRAREAL_RENDER=<dir>; optional ULTRAREAL_RENDER_SEED, _VIEW metres).
func TestRender(t *testing.T) {
	dir := os.Getenv("ULTRAREAL_RENDER")
	if dir == "" {
		t.Skip("set ULTRAREAL_RENDER=<dir> to render")
	}
	s := uint64(1234)
	if v, err := strconv.ParseUint(os.Getenv("ULTRAREAL_RENDER_SEED"), 10, 64); err == nil {
		s = v
	}
	view := 600.0
	if v, err := strconv.ParseFloat(os.Getenv("ULTRAREAL_RENDER_VIEW"), 64); err == nil {
		view = v
	}
	m := testModel(t, s)
	img := renderModel(m, view, 1200/view)
	f, err := os.Create(filepath.Join(dir, "pop-seed"+strconv.FormatUint(s, 10)+".png"))
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		t.Fatal(err)
	}
}

func renderModel(m *Model, view, ppm float64) *image.RGBA {
	c := m.plan.Center()
	n := int(view * ppm)
	img := image.NewRGBA(image.Rect(0, 0, n, n))
	x0, z0 := c.X-view/2, c.Z-view/2
	px := func(x, z float64) (int, int) { return int((x - x0) * ppm), int((z - z0) * ppm) }
	cols := map[settle.SurfaceKind]color.RGBA{
		settle.SurfaceNatural:  {60, 110, 60, 255},
		settle.SurfaceAsphalt:  {70, 70, 70, 255},
		settle.SurfaceSidewalk: {190, 190, 190, 255},
		settle.SurfaceYard:     {130, 190, 110, 255},
	}
	for j := range n {
		for i := range n {
			x, z := x0+(float64(i)+0.5)/ppm, z0+(float64(j)+0.5)/ppm
			col := cols[m.plan.Surface(x, z)]
			if m.bix.inside(x, z, 0) {
				col = color.RGBA{150, 90, 60, 255}
			}
			img.SetRGBA(i, j, col)
		}
	}
	line := func(a, b vec3, col color.RGBA) {
		d := a.distXZ(b)
		k := max(1, int(d*ppm*2))
		for s := 0; s <= k; s++ {
			p := a.lerp(b, float64(s)/float64(k))
			i, j := px(p[0], p[2])
			if i >= 0 && j >= 0 && i < n && j < n {
				img.SetRGBA(i, j, col)
			}
		}
	}
	g := m.graph
	g.Edges(func(a, b int32, k EdgeKind) {
		col := color.RGBA{30, 60, 220, 255}
		switch k {
		case EdgeCrossing:
			col = color.RGBA{250, 250, 0, 255}
		case EdgePath:
			col = color.RGBA{240, 120, 0, 255}
		}
		line(g.pos[a], g.pos[b], col)
	})
	dot := func(p vec3, r int, col color.RGBA) {
		ci, cj := px(p[0], p[2])
		for dj := -r; dj <= r; dj++ {
			for di := -r; di <= r; di++ {
				if i, j := ci+di, cj+dj; i >= 0 && j >= 0 && i < n && j < n {
					img.SetRGBA(i, j, col)
				}
			}
		}
	}
	for bi, b := range m.plan.Buildings() {
		e, ok := entranceOf(b)
		if !ok {
			dot(vec3{b.Origin[0], 0, b.Origin[2]}, 3, color.RGBA{255, 0, 255, 255})
			continue
		}
		p := localToWorld(b.Origin, b.Yaw, e.outside[0], 0, e.outside[2])
		col := color.RGBA{0, 200, 255, 255}
		if g.door[bi] < 0 {
			col = color.RGBA{255, 0, 0, 255}
		}
		dot(p, 2, col)
	}
	for _, ps := range g.parks {
		dot(ps.pos, 2, color.RGBA{255, 255, 255, 255})
	}
	if g.portal >= 0 {
		dot(g.pos[g.portal], 4, color.RGBA{255, 0, 0, 255})
	}
	_ = math.Pi
	return img
}
