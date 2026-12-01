package terrain

import (
	"context"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"ultrareal/core/world"
)

// TestRenderPreview writes shaded-relief previews of generated terrain when
// ULTRAREAL_RENDER=<dir> is set (a visual check of believability; skipped
// otherwise). ULTRAREAL_RENDER_SIZE sets the side in meters (default 4096),
// ULTRAREAL_RENDER_PRESETS is a comma-separated preset list (default region,forest,suburb).
func TestRenderPreview(t *testing.T) {
	dir := os.Getenv("ULTRAREAL_RENDER")
	if dir == "" {
		t.Skip("set ULTRAREAL_RENDER=<dir> to write previews")
	}
	size := 4096.0
	if s := os.Getenv("ULTRAREAL_RENDER_SIZE"); s != "" {
		v, err := strconv.ParseFloat(s, 64)
		if err != nil {
			t.Fatal(err)
		}
		size = v
	}
	presets := []string{"region", "forest", "suburb"}
	if s := os.Getenv("ULTRAREAL_RENDER_PRESETS"); s != "" {
		presets = strings.Split(s, ",")
	}
	for _, preset := range presets {
		cfg := world.DefaultConfig(preset, 7)
		g, err := New(cfg, Options{RegionCache: 64})
		if err != nil {
			t.Fatal(err)
		}
		start := time.Now()
		img := renderArea(t, g, size, 3)
		t.Logf("%s: rendered %.0f m in %v, regions %+v", preset, size, time.Since(start), g.RegionStats())
		f, err := os.Create(filepath.Join(dir, preset+".png"))
		if err != nil {
			t.Fatal(err)
		}
		if err := png.Encode(f, img); err != nil {
			t.Fatal(err)
		}
		f.Close()
	}
}

func renderArea(t *testing.T, g *Generator, size float64, lod uint8) *image.RGBA {
	step := float64(int(1) << lod)
	chunks := int(size / world.ChunkSizeM)
	per := int(world.ChunkSizeM / step)
	px := chunks * per
	img := image.NewRGBA(image.Rect(0, 0, px, px))
	c0 := -chunks / 2
	var tile Tile
	ctx := context.Background()
	for cz := 0; cz < chunks; cz++ {
		for cx := 0; cx < chunks; cx++ {
			c := world.ChunkCoord{X: int32(c0 + cx), Z: int32(c0 + cz)}
			if err := g.GenerateTile(ctx, c, lod, nil, nil, &tile); err != nil {
				t.Fatal(err)
			}
			for j := 0; j < per; j++ {
				for i := 0; i < per; i++ {
					o := j*tile.N + i
					h := float64(tile.Heights[o])
					nx, ny, nz := float64(tile.Normals[3*o])/127, float64(tile.Normals[3*o+1])/127, float64(tile.Normals[3*o+2])/127
					light := clamp01(0.35 + 0.75*(-0.5*nx+0.7*ny-0.5*nz))
					s := tile.Splat[4*o : 4*o+4]
					// grass, soil, rock, sand palette
					r := (float64(s[0])*70 + float64(s[1])*120 + float64(s[2])*130 + float64(s[3])*210) / 255
					gg := (float64(s[0])*120 + float64(s[1])*95 + float64(s[2])*125 + float64(s[3])*190) / 255
					b := (float64(s[0])*50 + float64(s[1])*60 + float64(s[2])*120 + float64(s[3])*140) / 255
					wl := math.NaN()
					var wk uint8
					if len(tile.Water) > 0 {
						wl, wk = float64(tile.Water[o]), tile.WaterKinds[o]
					}
					if !math.IsNaN(wl) && h < wl {
						d := clamp01((wl - h) / 30)
						r, gg, b = 40*(1-d)+10*d, 90*(1-d)+40*d, 140*(1-d)+90*d
						if wk == waterRiver {
							r, gg, b = 30, 150, 200
						} else if wk == waterLake {
							r, gg = r+10, gg+30
						}
						light = 1
					} else if tile.Aux[o]&AuxWet != 0 {
						r, gg, b = r*0.6, gg*0.7, b*0.9+40
					}
					img.SetRGBA(cx*per+i, cz*per+j, color.RGBA{uint8(clamp(r*light, 0, 255)), uint8(clamp(gg*light, 0, 255)), uint8(clamp(b*light, 0, 255)), 255})
				}
			}
		}
	}
	return img
}
