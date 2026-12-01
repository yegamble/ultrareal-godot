package veg

import (
	"context"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"testing"

	"ultrareal/core/world"
)

// TestRenderPreview writes top-down vegetation previews when
// ULTRAREAL_RENDER=<dir> is set (manual inspection; skipped otherwise).
// 1 px = 1 m; terrain shaded by height, water blue, trees as crown discs
// coloured by species, shrubs smaller, ground plants as dots.
func TestRenderPreview(t *testing.T) {
	dir := os.Getenv("ULTRAREAL_RENDER")
	if dir == "" {
		t.Skip("set ULTRAREAL_RENDER=<dir> to render previews")
	}
	for _, c := range []struct {
		name    string
		climate float64
		knob    float64
		chunks  int32
	}{
		{"veg-temperate", 0.5, 0.5, 8},
		{"veg-boreal", 0.3, 0.8, 8},
		{"veg-tropical", 0.95, 0.7, 8},
	} {
		cfg := world.DefaultConfig("forest", 3)
		cfg.Climate, cfg.VegetationDensity = c.climate, c.knob
		g, tg := newGen(t, cfg, Options{})
		size := int(c.chunks) * 64
		img := image.NewRGBA(image.Rect(0, 0, size, size))
		ox := -float64(size) / 2
		for py := 0; py < size; py++ {
			for px := 0; px < size; px++ {
				s, err := tg.Sample(context.Background(), ox+float64(px), ox+float64(py))
				if err != nil {
					t.Fatal(err)
				}
				v := uint8(max(0, min(255, 150+s.Height*0.4)))
				col := color.RGBA{v, v - v/8, v - v/4, 255}
				if (!math.IsNaN(s.Lake) && s.Height < s.Lake) || (tg.HasSea() && s.Height < 0) || s.Channel > 0.5 {
					col = color.RGBA{40, 80, 200, 255}
				}
				img.Set(px, py, col)
			}
		}
		colors := map[uint16]color.RGBA{
			Oak: {30, 90, 20, 255}, Beech: {60, 120, 30, 255}, Birch: {170, 200, 80, 255}, Alder: {20, 70, 60, 255},
			Spruce: {10, 50, 30, 255}, Pine: {40, 80, 50, 255}, TropicalBroadleaf: {0, 100, 0, 255}, Palm: {150, 170, 40, 255},
			Hazel: {120, 140, 40, 255}, Juniper: {70, 100, 90, 255}, DwarfWillow: {140, 150, 110, 255}, TropicalShrub: {80, 160, 60, 255},
			MeadowGrass: {230, 230, 60, 255}, Fern: {0, 200, 200, 255}, Reed: {255, 0, 255, 255},
		}
		half := c.chunks / 2
		for cz := -half; cz < half; cz++ {
			for cx := -half; cx < half; cx++ {
				cc := world.ChunkCoord{X: cx, Z: cz}
				for _, p := range chunkPlants(t, g, cc, 0) {
					x, z := worldPos(cc, p)
					sp := g.species[p.Species]
					r := 0.6
					if sp.Layer != LayerGround {
						r = sp.CrownRadiusM * float64(p.Scale)
					}
					disc(img, x-ox, z-ox, r, colors[p.Species])
				}
			}
		}
		f, err := os.Create(filepath.Join(dir, c.name+".png"))
		if err != nil {
			t.Fatal(err)
		}
		if err := png.Encode(f, img); err != nil {
			t.Fatal(err)
		}
		f.Close()
	}
}

func disc(img *image.RGBA, cx, cy, r float64, col color.RGBA) {
	for y := int(cy - r); y <= int(cy+r); y++ {
		for x := int(cx - r); x <= int(cx+r); x++ {
			if dx, dy := float64(x)+0.5-cx, float64(y)+0.5-cy; dx*dx+dy*dy <= r*r || (x == int(cx) && y == int(cy)) {
				if image.Pt(x, y).In(img.Rect) {
					img.SetRGBA(x, y, col)
				}
			}
		}
	}
}
