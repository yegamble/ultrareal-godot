// Package geography plans a regional map from ungraded terrain samples.
// It has no dependency on world streaming, resident state or rendering.
package geography

// Cell describes one square of the land survey. HeightDM is the elevation
// in decimetres, SlopePermille the local grade, and Fertility ranges from
// zero to 1000. A dry cell can contain a river near its centre.
type Cell struct {
	HeightDM      int
	Wet           bool
	SlopePermille int
	Fertility     int
	River         bool
}

// Labels are one-based. Zero marks water and unadministered land.
type division struct {
	countries, provinces []int
	seats, centres       []int
	parent               []int
}
