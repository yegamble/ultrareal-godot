package material

import (
	"encoding/json"
	"testing"
)

// wireNames is the Material enum of docs/PROTOCOL.md, in wire order.
var wireNames = []string{
	"concrete", "reinforced_concrete", "steel", "timber", "brick_masonry",
	"glass", "gypsum_board", "asphalt", "soil", "roof_shingle", "stone",
	"fabric", "ceramic", "plaster_painted", "vinyl_siding", "metal_sheet",
}

func TestTableMatchesProtocolEnum(t *testing.T) {
	tab := Table()
	if len(tab) != Count || Count != len(wireNames) {
		t.Fatalf("table has %d entries, Count %d, protocol %d", len(tab), Count, len(wireNames))
	}
	for i, p := range tab {
		if int(p.ID) != i {
			t.Errorf("entry %d has id %d", i, p.ID)
		}
		if p.Name != wireNames[i] || ID(i).String() != wireNames[i] {
			t.Errorf("entry %d name %q, want %q", i, p.Name, wireNames[i])
		}
	}
}

func TestPhysicalPlausibility(t *testing.T) {
	for _, p := range Table() {
		t.Run(p.Name, func(t *testing.T) {
			checks := []struct {
				name      string
				v, lo, hi float64
			}{
				{"density", p.Density, 300, 8000},
				{"friction", p.Friction, 0.05, 1.2},
				{"restitution", p.Restitution, 0, 0.95},
				{"E", p.YoungsModulus, 1e6, 3e11},
				{"tensile", p.TensileStrength, 1e3, 1e9},
				{"compressive", p.CompressiveStrength, 1e4, 2e9},
				{"shear", p.ShearStrength, 1e3, 1e9},
				{"flexural", p.FlexuralStrength, 1e3, 1e9},
				{"K_Ic", p.FractureToughness, 1e3, 2e8},
				{"yield strain", p.YieldStrain, 1e-5, 0.1},
				{"ultimate strain", p.UltimateStrain, 1e-5, 1},
			}
			for _, c := range checks {
				if !(c.v >= c.lo && c.v <= c.hi) {
					t.Errorf("%s = %g outside [%g, %g]", c.name, c.v, c.lo, c.hi)
				}
			}
			if p.UltimateStrain < p.YieldStrain {
				t.Errorf("ultimate strain below yield strain")
			}
			if p.Brittle && p.Ductility() > 4 {
				t.Errorf("brittle but ductility %.1f", p.Ductility())
			}
			if !p.Brittle && p.Ductility() < 2 {
				t.Errorf("ductile but ductility %.1f", p.Ductility())
			}
		})
	}
	// A few relative sanity checks that downstream physics relies on.
	g, _ := Get(Glass)
	s, _ := Get(Steel)
	tim, _ := Get(Timber)
	b, _ := Get(BrickMasonry)
	if g.FractureToughness >= tim.FractureToughness || g.FractureToughness >= s.FractureToughness {
		t.Error("glass must be less tough than timber and steel")
	}
	if b.TensileStrength >= b.CompressiveStrength/10 {
		t.Error("masonry must be far weaker in tension than compression")
	}
}

func TestJSONRoundTrip(t *testing.T) {
	data, err := json.Marshal(Table())
	if err != nil {
		t.Fatal(err)
	}
	var back []Properties
	if err := json.Unmarshal(data, &back); err != nil {
		t.Fatal(err)
	}
	for i := range back {
		if back[i] != Table()[i] {
			t.Errorf("entry %d changed in JSON round trip", i)
		}
	}
	var raw []map[string]any
	if err := json.Unmarshal(data, &raw); err != nil {
		t.Fatal(err)
	}
	for _, k := range []string{"id", "name", "density", "friction", "restitution", "youngs_modulus"} {
		if _, ok := raw[0][k]; !ok {
			t.Errorf("JSON lacks field %q", k)
		}
	}
}

func TestGetBounds(t *testing.T) {
	if _, ok := Get(ID(Count)); ok {
		t.Error("Get accepted an undefined id")
	}
	if ID(200).String() != "material(200)" {
		t.Error("String of undefined id")
	}
	defer func() {
		if recover() == nil {
			t.Error("MustGet did not panic on undefined id")
		}
	}()
	MustGet(ID(Count))
}
