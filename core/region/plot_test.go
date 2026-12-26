//go:build !race

package region

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/terrain"
)

// writeEvidence exports the same raw survey used by checkWinners. The
// 3 px square per sample is centred on its actual world coordinate.
func writeEvidence(t *testing.T, dir string, g *terrain.Generator, samples []terrain.Sample, sel Selection, lists [3][]Site) {
	t.Helper()
	value := g.Config().Seed
	save := func(ext string, data []byte) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(dir, fmt.Sprintf("%d.%s", value, ext)), data, 0644); err != nil {
			t.Fatal(err)
		}
	}
	save("txt", []byte(record(value, sel)))
	raw, err := json.MarshalIndent(sel, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	save("json", raw)
	const scale = 3
	img := image.NewRGBA(image.Rect(0, 0, side*scale, side*scale))
	for i, s := range samples {
		// Land tint interpolates between low ground and 120 m.
		h := uint8(min(120, max(0, s.Height)))
		fill := color.RGBA{127 + h, 164 + h/2, 121 + h/2, 255}
		if g.Wet(s) {
			fill = color.RGBA{88, 196, 219, 255}
			if s.WaterKind == proto.WaterSea && s.Water > s.Height {
				fill = color.RGBA{32, 95, 132, 255}
			}
		}
		for y := range scale {
			for x := range scale {
				img.SetRGBA(i%side*scale+x, i/side*scale+y, fill)
			}
		}
	}
	var raster bytes.Buffer
	if err := png.Encode(&raster, img); err != nil {
		t.Fatal(err)
	}
	var svg strings.Builder
	write := func(f string, args ...any) { fmt.Fprintf(&svg, f, args...) }
	write(`<svg width="1200" height="900" viewBox="0 0 1200 900" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
<rect width="1200" height="900" fill="#102029"/>
<g font-family="DejaVu Sans, sans-serif" fill="#f3f9f8">
<text x="24" y="44" font-size="26">Regional survey   /   Seed %d</text>
<text x="820" y="44" font-size="20">Rank 1    ·    penalty %d</text>
<image x="24" y="68" width="771" height="771" xlink:href="data:image/png;base64,%s"/>
`, value, sel.Alternatives[0].Penalty, base64.StdEncoding.EncodeToString(raster.Bytes()))
	for i, s := range sel.Alternatives[0].Sites {
		name := [...]string{"Coast", "Fields", "Hills"}[i]
		x := 25.5 + float64((s.XM+width/2)/step*scale)
		y := 69.5 + float64((s.ZM+width/2)/step*scale)
		r := s.RadiusM / step * scale
		write(`<g transform="translate(%.1f %.1f)">
<circle r="%d" fill="none" stroke="#102029" stroke-width="5"/>
<circle r="%d" fill="none" stroke="#ffdf71" stroke-width="3"/>
<circle r="14" fill="#102029"/>
<text y="6" font-size="16" text-anchor="middle">%d</text>
</g>
<g transform="translate(820 %d)" font-size="16">
<text fill="#ffdf71" font-size="21">%d   %s</text>
<text y="32">ID %d</text>
<text y="59">X %d m     Z %d m     r %d m</text>
<text y="86">Height %.3f m     Dry %d / %d</text>
<text y="113">Grade %d‰     Moisture %d‰</text>
<text y="140">Penalty %d     Rejected %d / 3249</text>
</g>
`, x, y, r, r, i+1, 98+i*211, i+1, name, s.ID, s.XM, s.ZM, s.RadiusM, float64(s.HeightMM)/1000, s.Dry, s.Total, s.SlopePermille, s.MoisturePermille, s.Penalty, 3249-len(lists[i]))
	}
	write(`<g font-size="16">
<rect x="820" y="720" width="22" height="16" fill="#205f84"/><text x="854" y="734">Submerged sea</text>
<rect x="820" y="754" width="22" height="16" fill="#58c4db"/><text x="854" y="768">Other wet samples</text>
<rect x="820" y="788" width="22" height="16" fill="#7fa479"/><text x="854" y="802">Dry low ground</text>
<rect x="820" y="822" width="22" height="16" fill="#f7e0b5"/><text x="854" y="836">Dry high ground (120 m or higher)</text>
<path d="M25 866v12m0 -6h96m0 -6v12" stroke="#f3f9f8" stroke-width="2"/>
<text x="134" y="878">512 m</text>
<text x="262" y="878">+X right   /   +Z down   /   Sampling interval 16 m</text>
</g></g></svg>`)
	save("svg", []byte(svg.String()))
}
