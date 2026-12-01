package env

import (
	"math"

	"ultrareal/core/world"
)

// LapseRate is the environmental temperature lapse rate of the standard
// atmosphere in kelvin per meter (6.5 K/km).
const LapseRate = 0.0065

// Climate is the seasonal baseline of a world, derived from Config.Climate
// (0 polar .. 1 tropical). All temperatures are at sea level.
type Climate struct {
	LatitudeDeg   float64 // derived latitude, northern hemisphere
	AnnualMeanC   float64 // mean annual temperature at sea level
	SeasonalAmpC  float64 // half the difference warmest - coldest season
	DiurnalAmpC   float64 // half the clear-sky day/night range
	DewDepressC   float64 // typical temperature minus dew point (daily mean)
	WindBaseMS    float64 // typical 10 m wind speed
	PrevailingDir float64 // direction the prevailing wind blows toward (radians, 0 = north, clockwise)
}

// warmestDay is the day of year with the highest seasonal temperature
// (about 19 July: the seasonal cycle lags the June solstice by ~4 weeks).
const warmestDay = 200.0

// LatitudeFor derives a latitude (degrees north) from the climate knob:
// 0 -> 85 (polar), 0.5 -> ~49 (cool temperate), 1 -> 0 (equator).
func LatitudeFor(climate float64) float64 {
	c := max(0, min(1, climate))
	return 85 * (1 - math.Pow(c, 1.25))
}

// NewClimate returns the climate baseline of cfg (flat worlds; planet worlds
// use the same derivation until the cube-sphere phase gives them real
// latitudes).
func NewClimate(cfg world.Config) Climate {
	c := max(0, min(1, cfg.Climate))
	lat := LatitudeFor(c)
	cl := Climate{
		LatitudeDeg: lat,
		// Zonal mean surface temperature is close to a quadratic in latitude
		// (about 27 C at the equator, -16 C at 80 N).
		AnnualMeanC: 27 - 0.0068*lat*lat,
		// Seasonal amplitude grows with latitude (insolation contrast).
		SeasonalAmpC: 1 + 0.22*lat,
		// Humid tropics have a smaller diurnal range than dry/continental air.
		DiurnalAmpC: 6 - 2*c,
		DewDepressC: 6.2 - 2*c,
		WindBaseMS:  3,
	}
	// Prevailing winds by latitude band: trade winds (blow toward the west
	// and the equator), mid-latitude westerlies (toward the east), polar
	// easterlies (toward the west).
	switch {
	case lat < 30:
		cl.PrevailingDir = 250 * deg
	case lat < 60:
		cl.PrevailingDir = 80 * deg
	default:
		cl.PrevailingDir = 260 * deg
	}
	return cl
}

// SeasonalMeanC returns the daily mean sea-level temperature for a
// fractional day of year (no weather anomaly).
func (c Climate) SeasonalMeanC(dayOfYear float64) float64 {
	return c.AnnualMeanC + c.SeasonalAmpC*math.Cos(2*math.Pi*(dayOfYear-warmestDay)/YearDays)
}

// WarmestMeanC returns the daily mean sea-level temperature of the warmest
// season (used for tree lines: trees need a warm season of about 10 C).
func (c Climate) WarmestMeanC() float64 { return c.AnnualMeanC + c.SeasonalAmpC }

// TemperatureAt shifts a sea-level temperature to altitude altM with the
// standard lapse rate.
func TemperatureAt(seaLevelC, altM float64) float64 { return seaLevelC - LapseRate*altM }

// TreeLineM returns the altitude above which trees cannot grow: where the
// warmest-season mean falls below 10 C.
func (c Climate) TreeLineM() float64 { return (c.WarmestMeanC() - 10) / LapseRate }

// diurnalShape is the normalized diurnal temperature cycle (max ~15:00,
// min ~03:00), in [-1, 1].
func diurnalShape(hour float64) float64 { return math.Cos(2 * math.Pi * (hour - 15) / 24) }

// SaturationVaporPressure returns the saturation vapour pressure over water
// in hPa (Magnus formula, Alduchov & Eskridge 1996 coefficients).
func SaturationVaporPressure(tc float64) float64 {
	return 6.1094 * math.Exp(17.625*tc/(tc+243.04))
}

// RelativeHumidity returns the relative humidity (0..1) of air at
// temperature tc with dew point dew.
func RelativeHumidity(tc, dew float64) float64 {
	return max(0, min(1, SaturationVaporPressure(dew)/SaturationVaporPressure(tc)))
}
