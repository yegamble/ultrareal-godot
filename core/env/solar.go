package env

import "math"

// Solar geometry. The calendar is a fixed 365-day year without leap days;
// time of day is local apparent solar time (12:00 = the sun crosses the
// meridian), so no equation-of-time or longitude correction is needed.

const (
	// DayS is the length of a day in seconds.
	DayS = 86400.0
	// YearDays is the length of the calendar year in days.
	YearDays = 365.0
	// YearS is the length of the calendar year in seconds.
	YearS = YearDays * DayS
	deg   = math.Pi / 180
)

// Declination returns the solar declination in radians for a fractional
// day of year (0 = 1 January 00:00). It uses Spencer's (1971) Fourier series,
// accurate to about 0.035 degrees, as in the NOAA solar calculator.
func Declination(dayOfYear float64) float64 {
	g := 2 * math.Pi / YearDays * dayOfYear // fractional year angle
	return 0.006918 - 0.399912*math.Cos(g) + 0.070257*math.Sin(g) -
		0.006758*math.Cos(2*g) + 0.000907*math.Sin(2*g) -
		0.002697*math.Cos(3*g) + 0.00148*math.Sin(3*g)
}

// SunPosition returns the solar elevation above the horizon and the azimuth
// (clockwise from north), both in radians, for latitude latDeg (degrees,
// north positive), a fractional day of year and local solar time hours.
func SunPosition(latDeg, dayOfYear, hour float64) (elevation, azimuth float64) {
	phi := latDeg * deg
	dec := Declination(dayOfYear)
	ha := (hour - 12) * 15 * deg // hour angle, negative in the morning
	sinEl := math.Sin(phi)*math.Sin(dec) + math.Cos(phi)*math.Cos(dec)*math.Cos(ha)
	sinEl = max(-1, min(1, sinEl))
	elevation = math.Asin(sinEl)
	// Azimuth from north, clockwise (east = +pi/2), via atan2 of the
	// east and north components of the sun vector.
	east := -math.Cos(dec) * math.Sin(ha)
	north := math.Cos(phi)*math.Sin(dec) - math.Sin(phi)*math.Cos(dec)*math.Cos(ha)
	azimuth = math.Atan2(east, north)
	if azimuth < 0 {
		azimuth += 2 * math.Pi
	}
	return elevation, azimuth
}

// SunDirection returns the unit vector from the ground toward the sun in
// world space: Y up, +X east, -Z north (Godot's forward is north).
func SunDirection(latDeg, dayOfYear, hour float64) [3]float64 {
	el, az := SunPosition(latDeg, dayOfYear, hour)
	c := math.Cos(el)
	return [3]float64{c * math.Sin(az), math.Sin(el), -c * math.Cos(az)}
}

// MoonPhase returns the lunar phase in [0, 1) (0 new, 0.5 full) for an
// absolute calendar time in seconds, using the mean synodic month. The
// phase at calendar time 0 is derived from the world seed by the caller.
func MoonPhase(calendarS, phase0 float64) float64 {
	const synodicS = 29.530588853 * DayS
	p := math.Mod(calendarS/synodicS+phase0, 1)
	if p < 0 {
		p++
	}
	return p
}
