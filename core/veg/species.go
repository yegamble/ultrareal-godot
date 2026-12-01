package veg

// Layer is the vertical stratum a species belongs to. Each layer has its own
// candidate grid; spacing is enforced within the tree and shrub layers.
type Layer uint8

// Layers.
const (
	LayerTree Layer = iota
	LayerShrub
	LayerGround
	numLayers
)

// String returns the layer name used in the species JSON.
func (l Layer) String() string {
	switch l {
	case LayerTree:
		return "tree"
	case LayerShrub:
		return "shrub"
	case LayerGround:
		return "ground"
	}
	return "layer?"
}

// MarshalText makes Layer a JSON string.
func (l Layer) MarshalText() ([]byte, error) { return []byte(l.String()), nil }

// Species describes one plant type: its ecological range and its geometry
// at scale 1. The table is exported to the client as WorldInfo
// info_json.species; the wire VEGETATION record refers to ID.
type Species struct {
	ID    uint16 `json:"id"`
	Name  string `json:"name"`
	Kind  string `json:"kind"` // broadleaf, conifer, palm, shrub, grass, fern, reed
	Layer Layer  `json:"layer"`
	// Tree: collidable trunk (the client builds a cylinder collider of
	// TrunkRadiusM * scale; other species are not collidable).
	Tree bool `json:"tree"`

	// Ecological range: mean annual temperature at the site (C, after the
	// altitude lapse rate) and soil moisture (0..1, terrain moisture), each
	// as {min, optimum, max}; the largest tolerated slope (rise/run).
	TempC    [3]float64 `json:"temp_c"`
	Moisture [3]float64 `json:"moisture"`
	SlopeMax float64    `json:"slope_max"`
	// Riparian affinity 0..1: how strongly the species concentrates along
	// streams and shores (alder, reeds).
	Riparian float64 `json:"riparian"`
	// Abundance is the relative weight among suitable species.
	Abundance float64 `json:"abundance"`

	// Geometry at scale 1 (meters). Instances are scaled uniformly by the
	// wire scale, drawn from a log-normal distribution (ScaleSigma) clamped
	// to Scale, reduced in poor habitat.
	HeightM      float64    `json:"height_m"`
	CrownRadiusM float64    `json:"crown_radius_m"`
	TrunkRadiusM float64    `json:"trunk_radius_m"`
	SpacingM     float64    `json:"spacing_m"` // minimum distance to other trees/shrubs of the layer (mean of both species)
	Scale        [2]float64 `json:"scale"`
	ScaleSigma   float64    `json:"scale_sigma"`
}

// Species IDs (stable: they are on the wire and in saves).
const (
	Oak uint16 = iota
	Beech
	Birch
	Alder
	Spruce
	Pine
	TropicalBroadleaf
	Palm
	Hazel
	Juniper
	DwarfWillow
	TropicalShrub
	MeadowGrass
	Fern
	Reed
	numSpecies
)

// maxTreeSpacing bounds SpacingM of tree species (conflict search radius).
const (
	maxTreeSpacing  = 6.0
	maxShrubSpacing = 2.2
)

// SpeciesTable returns the species table, indexed by ID. The values are
// stylized from European/boreal/tropical ecology (temperature and moisture
// optima, mature heights, typical stand spacing); they are plausible
// defaults, not measurements of a particular region.
func SpeciesTable() []Species {
	return []Species{
		{ID: Oak, Name: "oak", Kind: "broadleaf", Layer: LayerTree, Tree: true,
			TempC: [3]float64{3, 10, 18}, Moisture: [3]float64{0.25, 0.5, 0.85}, SlopeMax: 0.7, Abundance: 1,
			HeightM: 22, CrownRadiusM: 5.5, TrunkRadiusM: 0.4, SpacingM: 4.2, Scale: [2]float64{0.45, 1.35}, ScaleSigma: 0.2},
		{ID: Beech, Name: "beech", Kind: "broadleaf", Layer: LayerTree, Tree: true,
			TempC: [3]float64{4, 8.5, 14}, Moisture: [3]float64{0.4, 0.62, 0.9}, SlopeMax: 0.8, Abundance: 1,
			HeightM: 28, CrownRadiusM: 5, TrunkRadiusM: 0.35, SpacingM: 3.8, Scale: [2]float64{0.45, 1.3}, ScaleSigma: 0.18},
		{ID: Birch, Name: "birch", Kind: "broadleaf", Layer: LayerTree, Tree: true,
			TempC: [3]float64{-6, 4, 14}, Moisture: [3]float64{0.2, 0.55, 0.95}, SlopeMax: 0.9, Abundance: 0.6,
			HeightM: 18, CrownRadiusM: 3, TrunkRadiusM: 0.2, SpacingM: 3, Scale: [2]float64{0.4, 1.25}, ScaleSigma: 0.2},
		{ID: Alder, Name: "alder", Kind: "broadleaf", Layer: LayerTree, Tree: true,
			TempC: [3]float64{-2, 8, 16}, Moisture: [3]float64{0.6, 0.85, 1.01}, SlopeMax: 0.4, Riparian: 1, Abundance: 0.5,
			HeightM: 20, CrownRadiusM: 4, TrunkRadiusM: 0.3, SpacingM: 3.5, Scale: [2]float64{0.45, 1.25}, ScaleSigma: 0.18},
		{ID: Spruce, Name: "spruce", Kind: "conifer", Layer: LayerTree, Tree: true,
			TempC: [3]float64{-6, 2, 9}, Moisture: [3]float64{0.35, 0.65, 0.95}, SlopeMax: 1, Abundance: 1,
			HeightM: 30, CrownRadiusM: 2.8, TrunkRadiusM: 0.3, SpacingM: 3, Scale: [2]float64{0.4, 1.3}, ScaleSigma: 0.2},
		{ID: Pine, Name: "pine", Kind: "conifer", Layer: LayerTree, Tree: true,
			TempC: [3]float64{-8, 4, 16}, Moisture: [3]float64{0.1, 0.35, 0.75}, SlopeMax: 1.1, Abundance: 0.8,
			HeightM: 24, CrownRadiusM: 3.2, TrunkRadiusM: 0.3, SpacingM: 3.5, Scale: [2]float64{0.4, 1.3}, ScaleSigma: 0.2},
		{ID: TropicalBroadleaf, Name: "tropical_broadleaf", Kind: "broadleaf", Layer: LayerTree, Tree: true,
			TempC: [3]float64{16, 26, 33}, Moisture: [3]float64{0.45, 0.8, 1.01}, SlopeMax: 0.9, Abundance: 1,
			HeightM: 35, CrownRadiusM: 7, TrunkRadiusM: 0.6, SpacingM: 5, Scale: [2]float64{0.4, 1.3}, ScaleSigma: 0.22},
		{ID: Palm, Name: "palm", Kind: "palm", Layer: LayerTree, Tree: true,
			TempC: [3]float64{18, 26, 34}, Moisture: [3]float64{0.2, 0.6, 1.01}, SlopeMax: 0.5, Riparian: 0.4, Abundance: 0.6,
			HeightM: 15, CrownRadiusM: 3.5, TrunkRadiusM: 0.2, SpacingM: 4, Scale: [2]float64{0.5, 1.25}, ScaleSigma: 0.15},
		{ID: Hazel, Name: "hazel", Kind: "shrub", Layer: LayerShrub,
			TempC: [3]float64{2, 9, 17}, Moisture: [3]float64{0.3, 0.6, 0.9}, SlopeMax: 0.8, Abundance: 1,
			HeightM: 4, CrownRadiusM: 1.8, TrunkRadiusM: 0.06, SpacingM: 2.2, Scale: [2]float64{0.5, 1.3}, ScaleSigma: 0.2},
		{ID: Juniper, Name: "juniper", Kind: "shrub", Layer: LayerShrub,
			TempC: [3]float64{-8, 4, 18}, Moisture: [3]float64{0.05, 0.3, 0.7}, SlopeMax: 1.2, Abundance: 0.7,
			HeightM: 2.5, CrownRadiusM: 1, TrunkRadiusM: 0.05, SpacingM: 1.6, Scale: [2]float64{0.5, 1.4}, ScaleSigma: 0.22},
		{ID: DwarfWillow, Name: "dwarf_willow", Kind: "shrub", Layer: LayerShrub,
			TempC: [3]float64{-16, -6, 3}, Moisture: [3]float64{0.3, 0.7, 1.01}, SlopeMax: 0.9, Abundance: 1,
			HeightM: 0.6, CrownRadiusM: 0.6, TrunkRadiusM: 0.02, SpacingM: 1.2, Scale: [2]float64{0.5, 1.5}, ScaleSigma: 0.25},
		{ID: TropicalShrub, Name: "tropical_shrub", Kind: "shrub", Layer: LayerShrub,
			TempC: [3]float64{15, 25, 34}, Moisture: [3]float64{0.3, 0.75, 1.01}, SlopeMax: 0.9, Abundance: 1,
			HeightM: 3, CrownRadiusM: 1.5, TrunkRadiusM: 0.05, SpacingM: 2, Scale: [2]float64{0.5, 1.3}, ScaleSigma: 0.2},
		{ID: MeadowGrass, Name: "meadow_grass", Kind: "grass", Layer: LayerGround,
			TempC: [3]float64{-14, 10, 34}, Moisture: [3]float64{0.1, 0.5, 0.95}, SlopeMax: 1, Abundance: 1,
			HeightM: 0.6, CrownRadiusM: 0.35, SpacingM: 0, Scale: [2]float64{0.5, 1.5}, ScaleSigma: 0.25},
		{ID: Fern, Name: "fern", Kind: "fern", Layer: LayerGround,
			TempC: [3]float64{0, 12, 32}, Moisture: [3]float64{0.4, 0.75, 1.01}, SlopeMax: 1, Abundance: 1,
			HeightM: 0.8, CrownRadiusM: 0.5, SpacingM: 0, Scale: [2]float64{0.5, 1.4}, ScaleSigma: 0.2},
		{ID: Reed, Name: "reed", Kind: "reed", Layer: LayerGround,
			TempC: [3]float64{-4, 12, 33}, Moisture: [3]float64{0.65, 0.95, 1.01}, SlopeMax: 0.25, Riparian: 1, Abundance: 1,
			HeightM: 2.2, CrownRadiusM: 0.4, SpacingM: 0, Scale: [2]float64{0.6, 1.3}, ScaleSigma: 0.15},
	}
}

// bell is a smooth asymmetric suitability curve: 1 at opt, falling
// quadratically to 0 at lo and hi.
func bell(x float64, r [3]float64) float64 {
	var d float64
	if x < r[1] {
		d = (r[1] - x) / (r[1] - r[0])
	} else {
		d = (x - r[1]) / (r[2] - r[1])
	}
	return max(0, 1-d*d)
}
