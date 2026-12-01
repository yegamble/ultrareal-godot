package env

import "math"

// Surface state integrated from the weather: ground wetness and snow pack.
// It is advanced on a fixed sim-time grid (gridS) so that the result at a
// given sim time does not depend on how the time was split into ticks.

const (
	gridS = 60.0 // integration step (sim seconds)

	interceptMM  = 0.8   // water held by surfaces when fully wet (mm)
	freshSnowRho = 100.0 // density of new snow (kg/m^3)
	maxSnowRho   = 400.0 // settled snow density reached by compaction
	compactTauS  = 6 * DayS
	degreeDayMM  = 4.0    // melt per degree above 0 C per day (mm w.e.), typical 3-5
	radMeltMM    = 3.0    // extra melt per day under full clear-sky sun at high elevation
	rainHeatK    = 0.0125 // mm of melt per mm of rain per kelvin (c_w / L_f = 4.18/334)
	dewMMH       = 0.03   // dew deposition on clear, saturated nights (mm/h)
)

// surface is the slowly integrating ground state.
type surface struct {
	WaterMM float64 `json:"water_mm"` // intercepted liquid water 0..interceptMM
	SWEMM   float64 `json:"swe_mm"`   // snow water equivalent (kg/m^2)
	DepthM  float64 `json:"depth_m"`  // snow depth
}

// Wetness is the wire value 0..1.
func (s *surface) Wetness() float64 { return clamp01(s.WaterMM / interceptMM) }

// step advances the state by h seconds under weather w (evaluated at the
// step midpoint) with the sun at elevation sunEl (radians).
func (s *surface) step(w *Weather, sunEl, h float64) {
	hh := h / 3600 // hours
	snow := w.PrecipMMH * w.SnowFrac * hh
	rain := w.PrecipMMH * (1 - w.SnowFrac) * hh
	sun := max(0, math.Sin(sunEl)) * (1 - 0.75*w.Cloud) // relative clear-sky irradiance

	// Snow pack: accumulation, compaction, melt (degree-day + radiation +
	// rain-on-snow heat).
	if snow > 0 {
		s.SWEMM += snow
		s.DepthM += snow / freshSnowRho // 1 mm w.e. -> 1 cm at 100 kg/m^3
	}
	melt := 0.0
	if s.SWEMM > 0 {
		rho := s.SWEMM / max(s.DepthM, 1e-9)
		rho += (maxSnowRho - rho) * (1 - math.Exp(-h/compactTauS))
		if w.TempC > 0 {
			melt = degreeDayMM*w.TempC*h/DayS + rainHeatK*rain*w.TempC
		}
		if w.TempC > -2 {
			melt += radMeltMM * sun * h / DayS
		}
		melt = min(melt, s.SWEMM)
		s.SWEMM -= melt
		if s.SWEMM < 1e-6 {
			s.SWEMM, s.DepthM = 0, 0
		} else {
			s.DepthM = s.SWEMM / rho
		}
	}

	// Intercepted water: rain and melt water wet surfaces; evaporation from
	// the vapour-pressure deficit (aerodynamic term) and sunshine
	// (radiative term), much slower below freezing; dew on calm saturated
	// clear nights.
	vpd := SaturationVaporPressure(w.TempC) * (1 - w.RH) // hPa
	evap := (0.02*vpd*(1+0.3*w.WindMS) + 0.35*sun) * hh
	if w.TempC < 0 {
		evap *= 0.3
	}
	dew := 0.0
	if w.RH > 0.97 && sun == 0 && w.Cloud < 0.5 {
		dew = dewMMH * hh
	}
	s.WaterMM = min(interceptMM, max(0, s.WaterMM+rain+melt+dew-evap))
}

// sane reports whether the state is finite and within physical bounds.
func (s *surface) sane() bool {
	ok := func(v float64) bool { return !math.IsNaN(v) && !math.IsInf(v, 0) && v >= 0 }
	return ok(s.WaterMM) && ok(s.SWEMM) && ok(s.DepthM) && s.WaterMM <= interceptMM
}
