// Package material is the physical material table of the simulation core.
//
// Every value is in SI units (kg/m³, Pa, Pa·√m, dimensionless strain). The
// numbers are representative published values for the generic construction
// product named in each entry (order of magnitude and typical mid-range, not
// design values with safety factors). Composite products (reinforced
// concrete, masonry) carry smeared "equivalent" member-level values, which is
// what an approximate structural graph needs.
//
// The table is sent to Godot inside WorldInfo.info_json.materials, so the
// JSON field names are part of the integration contract (docs/PROTOCOL.md).
package material

import "fmt"

// ID is the wire value of a material (docs/PROTOCOL.md, "Material").
type ID uint8

// Material ids. The numeric values are fixed by the wire protocol.
const (
	Concrete ID = iota
	ReinforcedConcrete
	Steel
	Timber
	BrickMasonry
	Glass
	GypsumBoard
	Asphalt
	Soil
	RoofShingle
	Stone
	Fabric
	Ceramic
	PlasterPainted
	VinylSiding
	MetalSheet

	// Count is the number of defined materials.
	Count int = iota
)

// Properties are the physical properties of one material.
type Properties struct {
	ID   ID     `json:"id"`
	Name string `json:"name"`

	Density     float64 `json:"density"`     // kg/m³ (bulk, as built)
	Friction    float64 `json:"friction"`    // Coulomb coefficient against generic dry surfaces
	Restitution float64 `json:"restitution"` // coefficient of restitution for hard impacts, 0..1

	YoungsModulus       float64 `json:"youngs_modulus"`       // Pa
	TensileStrength     float64 `json:"tensile_strength"`     // Pa, direct tension (ultimate)
	CompressiveStrength float64 `json:"compressive_strength"` // Pa, crushing (or yield for metals)
	ShearStrength       float64 `json:"shear_strength"`       // Pa, member-level shear capacity stress
	FlexuralStrength    float64 `json:"flexural_strength"`    // Pa, modulus of rupture / bending strength (or yield)
	FractureToughness   float64 `json:"fracture_toughness"`   // Pa·√m, mode-I K_Ic

	// Plastic deformation characteristic: strain at the end of the elastic
	// range and strain at failure. Their ratio is the ductility.
	YieldStrain    float64 `json:"yield_strain"`
	UltimateStrain float64 `json:"ultimate_strain"`
	// Brittle materials fail without significant plastic deformation
	// (shatter / crack); ductile ones bend and dent first.
	Brittle bool `json:"brittle"`
}

// Ductility is UltimateStrain / YieldStrain (≈1 for brittle materials).
func (p Properties) Ductility() float64 {
	if p.YieldStrain <= 0 {
		return 1
	}
	return p.UltimateStrain / p.YieldStrain
}

// table is indexed by ID. It is never mutated; accessors return copies.
var table = [...]Properties{
	// Plain normal-weight concrete, class C25/30.
	// Source: EN 1992-1-1:2004 Table 3.1 (fck 25-30 MPa, fctm 2.6 MPa, Ecm 31 GPa,
	// εc2 0.2 %, εcu2 0.35 %); modulus of rupture 0.62·√fc (ACI 318-19 §19.2.3);
	// K_Ic 0.8-1.4 MPa·√m (Bažant & Planas 1998). Shear: unreinforced member
	// diagonal-tension capacity ≈ v_min of EN 1992-1-1 §6.2.2.
	Concrete: {
		ID: Concrete, Name: "concrete",
		Density: 2400, Friction: 0.6, Restitution: 0.15,
		YoungsModulus: 31e9, TensileStrength: 2.6e6, CompressiveStrength: 30e6,
		ShearStrength: 0.6e6, FlexuralStrength: 3.4e6, FractureToughness: 1.0e6,
		YieldStrain: 0.002, UltimateStrain: 0.0035, Brittle: true,
	},
	// Reinforced concrete C30/37 with ~1 % B500 reinforcement; smeared member values.
	// Source: EN 1991-1-1 Table A.1 (25 kN/m³); EN 1992-1-1 Table 3.1, §6.2.2;
	// equivalent flexural stress = M_Rd / (b·h²/6) for ρ≈0.5-1 % (≈11-13 MPa);
	// rebar yield 500 MPa / 200 GPa = 0.25 %, member ultimate strain ~2 % (class B steel).
	ReinforcedConcrete: {
		ID: ReinforcedConcrete, Name: "reinforced_concrete",
		Density: 2500, Friction: 0.6, Restitution: 0.15,
		YoungsModulus: 33e9, TensileStrength: 5e6, CompressiveStrength: 30e6,
		ShearStrength: 0.9e6, FlexuralStrength: 12e6, FractureToughness: 1.2e6,
		YieldStrain: 0.0025, UltimateStrain: 0.02, Brittle: false,
	},
	// Structural steel S275.
	// Source: EN 1993-1-1:2005 Table 3.1 (fy 275, fu 430 MPa, E 210 GPa);
	// EN 10025-2 elongation ≥ 22 %; shear yield fy/√3; K_Ic 50-150 MPa·√m (Ashby).
	Steel: {
		ID: Steel, Name: "steel",
		Density: 7850, Friction: 0.6, Restitution: 0.6,
		YoungsModulus: 210e9, TensileStrength: 430e6, CompressiveStrength: 275e6,
		ShearStrength: 159e6, FlexuralStrength: 275e6, FractureToughness: 80e6,
		YieldStrain: 0.0013, UltimateStrain: 0.2, Brittle: false,
	},
	// Softwood structural timber, strength class C24, along the grain.
	// Source: EN 338:2016 Table 1 (fm 24, ft0 14.5, fc0 21, fv 4.0 MPa,
	// E0,mean 11 GPa, ρmean 420 kg/m³); K_Ic for a crack across the grain
	// 1-3 MPa·√m (Wood Handbook FPL-GTR-282, ch. 5); along the grain ~0.3.
	Timber: {
		ID: Timber, Name: "timber",
		Density: 420, Friction: 0.45, Restitution: 0.45,
		YoungsModulus: 11e9, TensileStrength: 14.5e6, CompressiveStrength: 21e6,
		ShearStrength: 4.0e6, FlexuralStrength: 24e6, FractureToughness: 2.0e6,
		YieldStrain: 0.0022, UltimateStrain: 0.005, Brittle: false,
	},
	// Clay brick masonry in general-purpose mortar M5-M10 (solid units).
	// Source: EN 1996-1-1:2005 §3.6 (fk 4-8 MPa, E = 1000·fk, fvk0 0.2-0.3 MPa,
	// fxk 0.1-0.4 MPa, εmu 0.35 %); EN 1991-1-1 Table A.1 (18-19 kN/m³).
	BrickMasonry: {
		ID: BrickMasonry, Name: "brick_masonry",
		Density: 1900, Friction: 0.6, Restitution: 0.1,
		YoungsModulus: 6e9, TensileStrength: 0.25e6, CompressiveStrength: 6e6,
		ShearStrength: 0.3e6, FlexuralStrength: 0.4e6, FractureToughness: 0.6e6,
		YieldStrain: 0.001, UltimateStrain: 0.0035, Brittle: true,
	},
	// Annealed soda-lime float glass.
	// Source: EN 572-1:2012 (ρ 2500, E 70 GPa, characteristic bending strength
	// 45 MPa); K_Ic 0.75 MPa·√m (Wiederhorn 1969); compressive ~1 GPa.
	Glass: {
		ID: Glass, Name: "glass",
		Density: 2500, Friction: 0.4, Restitution: 0.55,
		YoungsModulus: 70e9, TensileStrength: 45e6, CompressiveStrength: 1000e6,
		ShearStrength: 45e6, FlexuralStrength: 45e6, FractureToughness: 0.75e6,
		YieldStrain: 0.00064, UltimateStrain: 0.00064, Brittle: true,
	},
	// Paper-faced gypsum plasterboard, 12.5 mm type A.
	// Source: EN 520:2004 (≈8.5 kg/m² → ~680 kg/m³; breaking load → bending
	// strength ~4-6 MPa); gypsum ft 1-1.6 MPa, fc ~5 MPa, E 2-3 GPa,
	// K_Ic 0.1-0.3 MPa·√m (Gypsum Association GA-235; Sanjayan 2017).
	GypsumBoard: {
		ID: GypsumBoard, Name: "gypsum_board",
		Density: 700, Friction: 0.5, Restitution: 0.2,
		YoungsModulus: 2.5e9, TensileStrength: 1.5e6, CompressiveStrength: 5e6,
		ShearStrength: 1.0e6, FlexuralStrength: 4e6, FractureToughness: 0.2e6,
		YieldStrain: 0.0015, UltimateStrain: 0.002, Brittle: true,
	},
	// Dense-graded hot-mix asphalt concrete at ~20 °C (strongly temperature dependent).
	// Source: EN 12697-26 stiffness modulus 3-7 GPa; indirect tensile strength
	// 0.8-1.5 MPa (EN 12697-23); ρ 2300-2400; tyre/dry asphalt μ 0.7-0.9.
	Asphalt: {
		ID: Asphalt, Name: "asphalt",
		Density: 2350, Friction: 0.7, Restitution: 0.2,
		YoungsModulus: 4e9, TensileStrength: 1.0e6, CompressiveStrength: 4e6,
		ShearStrength: 0.8e6, FlexuralStrength: 2e6, FractureToughness: 0.5e6,
		YieldStrain: 0.0003, UltimateStrain: 0.005, Brittle: false,
	},
	// Compacted silty-clayey soil, medium dense / stiff.
	// Source: Das, Principles of Geotechnical Engineering (8th ed.) tables 2.x, 12.x:
	// ρ 1700-1900, E 10-100 MPa, φ' 25-32° (μ = tan φ'), undrained shear
	// strength 50-100 kPa, unconfined compression 100-400 kPa.
	Soil: {
		ID: Soil, Name: "soil",
		Density: 1800, Friction: 0.55, Restitution: 0.05,
		YoungsModulus: 30e6, TensileStrength: 5e3, CompressiveStrength: 200e3,
		ShearStrength: 50e3, FlexuralStrength: 10e3, FractureToughness: 5e3,
		YieldStrain: 0.005, UltimateStrain: 0.05, Brittle: false,
	},
	// Glass-fibre-mat asphalt roofing shingle (laminated), bulk.
	// Source: ASTM D3462 / manufacturer data: 10-12 kg/m² installed at ~7 mm
	// double coverage → ~1500 kg/m³; mat tensile a few MPa (approximate:
	// mechanical data for shingles are sparse; values are order-of-magnitude).
	RoofShingle: {
		ID: RoofShingle, Name: "roof_shingle",
		Density: 1500, Friction: 0.75, Restitution: 0.1,
		YoungsModulus: 1e9, TensileStrength: 5e6, CompressiveStrength: 10e6,
		ShearStrength: 2e6, FlexuralStrength: 3e6, FractureToughness: 0.5e6,
		YieldStrain: 0.005, UltimateStrain: 0.03, Brittle: false,
	},
	// Dimension building stone (granite / dense limestone, intact rock).
	// Source: ASTM C615/C568 minimums; Goodman, Introduction to Rock Mechanics
	// (1989) Table 3.1: granite ρ 2650, E 50-70 GPa, UCS 100-250 MPa, ft 7-25 MPa;
	// K_Ic 1-2 MPa·√m (Atkinson 1987).
	Stone: {
		ID: Stone, Name: "stone",
		Density: 2650, Friction: 0.6, Restitution: 0.3,
		YoungsModulus: 50e9, TensileStrength: 7e6, CompressiveStrength: 120e6,
		ShearStrength: 12e6, FlexuralStrength: 10e6, FractureToughness: 1.5e6,
		YieldStrain: 0.002, UltimateStrain: 0.0025, Brittle: true,
	},
	// Woven upholstery textile (polyester/cotton), bulk incl. air.
	// Source: fibre density 1380-1540 kg/m³ at ~40 % packing; woven fabric
	// tensile 20-60 MPa per cross-section, elongation at break 15-35 %
	// (ISO 13934-1 test data); no meaningful compressive/bending capacity.
	Fabric: {
		ID: Fabric, Name: "fabric",
		Density: 600, Friction: 0.6, Restitution: 0.1,
		YoungsModulus: 0.2e9, TensileStrength: 30e6, CompressiveStrength: 0.1e6,
		ShearStrength: 1e6, FlexuralStrength: 0.1e6, FractureToughness: 2e6,
		YieldStrain: 0.03, UltimateStrain: 0.25, Brittle: false,
	},
	// Fired clay ceramic (roof tiles, wall/floor tiles, vitreous sanitaryware).
	// Source: EN 1304 / EN 539-1 (clay roof tiles ρ 1900-2100, bending 10-15 MPa);
	// Ashby, Materials Selection (brick/porcelain E 20-70 GPa, K_Ic 0.8-1.5 MPa·√m).
	Ceramic: {
		ID: Ceramic, Name: "ceramic",
		Density: 2000, Friction: 0.5, Restitution: 0.3,
		YoungsModulus: 30e9, TensileStrength: 6e6, CompressiveStrength: 60e6,
		ShearStrength: 6e6, FlexuralStrength: 12e6, FractureToughness: 1.0e6,
		YieldStrain: 0.0004, UltimateStrain: 0.0004, Brittle: true,
	},
	// Painted lime-cement render / plaster (EN 998-1 GP, class CS II-III).
	// Source: EN 998-1:2016 (compressive 1.5-7.5 MPa); ρ 1600-1800; E ~5-10 GPa;
	// mortar K_Ic ~0.3 MPa·√m.
	PlasterPainted: {
		ID: PlasterPainted, Name: "plaster_painted",
		Density: 1700, Friction: 0.6, Restitution: 0.15,
		YoungsModulus: 7e9, TensileStrength: 1.0e6, CompressiveStrength: 5e6,
		ShearStrength: 0.8e6, FlexuralStrength: 2e6, FractureToughness: 0.3e6,
		YieldStrain: 0.0007, UltimateStrain: 0.001, Brittle: true,
	},
	// Rigid PVC (PVC-U) siding.
	// Source: ASTM D3679 / D4216 cell class; PVC-U ρ 1380-1450, E 2.4-3.0 GPa,
	// tensile yield 40-50 MPa, flexural 70-80 MPa, elongation at break 40-80 %,
	// K_Ic 2-4 MPa·√m (Ashby).
	VinylSiding: {
		ID: VinylSiding, Name: "vinyl_siding",
		Density: 1400, Friction: 0.4, Restitution: 0.4,
		YoungsModulus: 2.8e9, TensileStrength: 45e6, CompressiveStrength: 60e6,
		ShearStrength: 35e6, FlexuralStrength: 75e6, FractureToughness: 3e6,
		YieldStrain: 0.02, UltimateStrain: 0.4, Brittle: false,
	},
	// Hot-dip galvanised steel sheet, S250GD/DX51D (garage doors, cladding).
	// Source: EN 10346:2015 (ReH ≥ 250 MPa, Rm ≥ 330 MPa, A80 ≥ 22 %), E 210 GPa.
	MetalSheet: {
		ID: MetalSheet, Name: "metal_sheet",
		Density: 7850, Friction: 0.45, Restitution: 0.5,
		YoungsModulus: 210e9, TensileStrength: 330e6, CompressiveStrength: 250e6,
		ShearStrength: 145e6, FlexuralStrength: 250e6, FractureToughness: 60e6,
		YieldStrain: 0.0012, UltimateStrain: 0.22, Brittle: false,
	},
}

// Get returns the properties of id and whether id is a defined material.
func Get(id ID) (Properties, bool) {
	if int(id) >= len(table) {
		return Properties{}, false
	}
	return table[id], true
}

// MustGet returns the properties of id. It panics on an undefined id, which
// is a programming error inside the core (ids from the wire are validated
// with Get).
func MustGet(id ID) Properties {
	p, ok := Get(id)
	if !ok {
		panic(fmt.Sprintf("material: undefined id %d", id))
	}
	return p
}

// Table returns a copy of all materials in id order, ready for JSON encoding.
func Table() []Properties {
	out := make([]Properties, len(table))
	copy(out, table[:])
	return out
}

// String returns the snake_case wire name of the material.
func (id ID) String() string {
	if p, ok := Get(id); ok {
		return p.Name
	}
	return fmt.Sprintf("material(%d)", uint8(id))
}
