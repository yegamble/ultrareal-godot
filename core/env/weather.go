package env

import (
	"math"

	"ultrareal/core/seed"
)

// Weather is the instantaneous atmospheric state at the reference altitude
// (sea level) of the world.
type Weather struct {
	PressureHPa float64 // mean sea-level pressure
	Cloud       float64 // cloud cover fraction 0..1
	PrecipMMH   float64 // precipitation rate, liquid-water equivalent (mm/h)
	SnowFrac    float64 // share of PrecipMMH falling as snow 0..1
	Storm       float64 // thunderstorm intensity 0..1 (drives lightning)
	WindMS      float64 // mean 10 m wind speed (without gusts)
	WindDir     float64 // direction the wind blows toward (radians from north, clockwise)
	GustMS      float64 // instantaneous wind speed including gusts
	GustDir     float64 // instantaneous direction including turbulence
	TempC       float64 // 2 m air temperature
	DewC        float64 // dew point
	RH          float64 // relative humidity 0..1
	Fog         float64 // fog density 0..1 (see fogVisibility)
}

// noise1 is 1D gradient noise with a quintic fade (C2-continuous), value in
// about [-1, 1]. Lattice gradients are a pure hash of (layer seed, index).
func noise1(s uint64, x float64) float64 {
	x0 := math.Floor(x)
	i := int64(x0)
	f := x - x0
	g0 := grad1(s, i)
	g1 := grad1(s, i+1)
	u := f * f * f * (f*(f*6-15) + 10)
	return 2 * (g0*f + u*(g1*(f-1)-g0*f))
}

func grad1(s uint64, i int64) float64 {
	return seed.Unit01(seed.Mix64(s^uint64(i)*0x9e3779b97f4a7c15))*2 - 1
}

// fbm1 sums octaves of noise1 (lacunarity ~2), normalized to about [-1, 1].
func fbm1(s uint64, x float64, octaves int, gain float64) float64 {
	sum, amp, norm := 0.0, 1.0, 0.0
	for o := 0; o < octaves; o++ {
		sum += amp * noise1(s+uint64(o)*0x632be59bd9b4e019, x)
		norm += amp
		amp *= gain
		x = x*2.03 + 17.31
	}
	return sum / norm
}

func clamp01(v float64) float64 { return max(0, min(1, v)) }

func smoothstep(e0, e1, x float64) float64 {
	t := clamp01((x - e0) / (e1 - e0))
	return t * t * (3 - 2*t)
}

// lerp is exact at both ends (t = 0 gives a, t = 1 gives b).
func lerp(a, b, t float64) float64 { return a*(1-t) + b*t }

// layer seeds of the weather process (seed.EnvEvents keys).
const (
	kPressure = iota + 1
	kMoisture
	kFront
	kBands
	kAirmass
	kCells
	kDir
	kGust
	kGustDir
	kLightning
	kMoon
	kCloudDetail
)

// process is the natural weather of one world: a pure function of sim time.
type process struct {
	cl    Climate
	calm  bool // EnvComplexity 0: weather disabled (clear, light wind)
	tier  int  // EnvComplexity: 1 synoptic only (no convection, no gusts), 2 full, 3-4 full + finer turbulence
	sPres uint64
	sMois uint64
	sFrnt uint64
	sBand uint64
	sAir  uint64
	sCell uint64
	sDir  uint64
	sGust uint64
	sGdir uint64
	sCld  uint64
	sLgt  uint64
}

func newProcess(worldSeed uint64, cl Climate, tier int) process {
	d := func(k int64) uint64 { return seed.Derive(worldSeed, seed.EnvEvents, k) }
	return process{cl: cl, calm: tier <= 0, tier: tier,
		sPres: d(kPressure), sMois: d(kMoisture), sFrnt: d(kFront), sBand: d(kBands),
		sAir: d(kAirmass), sCell: d(kCells), sDir: d(kDir), sGust: d(kGust),
		sGdir: d(kGustDir), sCld: d(kCloudDetail), sLgt: d(kLightning)}
}

// Time scales of the stochastic process (seconds).
const (
	synopticS   = 3.5 * DayS // pressure systems pass every few days
	moistureS   = 2.2 * DayS
	airmassS    = 4.5 * DayS
	dirS        = 2.5 * DayS
	frontDetail = 5 * 3600.0
	bandS       = 70 * 60.0 // mesoscale rain bands
	cellS       = 50 * 60.0 // convective cells
	gustS       = 7.0       // gusts
	gustDirS    = 25.0
)

// pressureAnom returns the synoptic pressure anomaly (about -1..1) and its
// rate of change per synoptic period.
func (p *process) pressureAnom(t float64) (a, rate float64) {
	const h = 900.0
	a = fbm1(p.sPres, t/synopticS, 3, 0.5)
	rate = (fbm1(p.sPres, (t+h)/synopticS, 3, 0.5) - fbm1(p.sPres, (t-h)/synopticS, 3, 0.5)) / (2 * h) * synopticS
	return a, rate
}

// stormIntensity is the convective part only (cheap; used for lightning).
func (p *process) convective(t, tc, moist, hour float64) float64 {
	if p.tier <= 1 { // calm, or synoptic-only weather: no convection, no lightning
		return 0
	}
	heat := math.Pow(0.5+0.5*math.Cos(2*math.Pi*(hour-16)/24), 4) // afternoon heating
	instab := smoothstep(14, 26, tc) * smoothstep(-0.3, 0.6, moist) * heat
	cell := smoothstep(0.05, 0.65, fbm1(p.sCell, t/cellS, 2, 0.5))
	return clamp01(1.8 * instab * cell)
}

// at evaluates the natural weather at sim time t for the calendar position
// (dayOfYear, hour). gusts selects whether the high-frequency turbulence is
// evaluated (not needed for slow integrations).
func (p *process) at(t, dayOfYear, hour float64, gusts bool) Weather {
	cl := &p.cl
	var w Weather
	tMean := cl.SeasonalMeanC(dayOfYear)
	if p.calm {
		w.PressureHPa, w.Cloud, w.WindMS, w.WindDir = 1015, 0.05, 2, cl.PrevailingDir
		w.TempC = tMean + cl.DiurnalAmpC*diurnalShape(hour)
		w.DewC = tMean - cl.DewDepressC
		w.DewC = min(w.DewC, w.TempC)
		w.RH = RelativeHumidity(w.TempC, w.DewC)
		w.GustMS, w.GustDir = w.WindMS, w.WindDir
		return w
	}
	a, rate := p.pressureAnom(t)
	moist := fbm1(p.sMois, t/moistureS, 2, 0.5)
	w.PressureHPa = 1013 + 14*a

	// Frontal forcing: low and falling pressure with a moist air mass.
	force := 0.65*(-a) + 0.35*(-rate) + 0.5*moist + 0.25*fbm1(p.sFrnt, t/frontDetail, 2, 0.5)
	cloud := smoothstep(-0.35, 0.6, force)
	band := 0.5 + 0.5*fbm1(p.sBand, t/bandS, 2, 0.5)
	front := 4 * smoothstep(0.4, 1.1, force) * (0.45 + 0.55*band)

	// Air mass temperature anomaly and the diurnal cycle damped by cloud.
	air := 3.5 * fbm1(p.sAir, t/airmassS, 2, 0.5)
	daily := tMean + air
	storm := p.convective(t, daily+cl.DiurnalAmpC*diurnalShape(hour), moist, hour)
	cloud = max(cloud, 0.95*smoothstep(0.02, 0.5, storm))
	// fair-weather cumulus / thin cirrus texture
	cloud = clamp01(cloud + 0.08*fbm1(p.sCld, t/(3*3600), 2, 0.5))
	// Precipitable water follows the saturation vapour pressure of the air
	// mass (Clausius-Clapeyron): cold air yields little precipitation.
	water := 0.25 + 0.75*min(1.3, SaturationVaporPressure(daily)/SaturationVaporPressure(15))
	precip := (front + 24*storm*math.Sqrt(storm)) * water * smoothstep(0.55, 0.8, cloud)

	// evaporative cooling under rain (fronts and storm outflow)
	w.TempC = daily + cl.DiurnalAmpC*(1-0.65*cloud)*diurnalShape(hour) - 1.2*smoothstep(0.4, 1.1, force) - 1.5*smoothstep(0, 1, storm)
	dew := daily - cl.DewDepressC*(1-0.45*moist)*(1-0.4*cloud)
	// rain moistens the boundary layer toward saturation
	dew += (w.TempC - dew) * min(0.95, 0.9*smoothstep(0.4, 1.1, force)+0.8*smoothstep(0, 1, storm))
	w.DewC = min(dew, w.TempC)
	w.RH = RelativeHumidity(w.TempC, w.DewC)

	// Wind: stronger around deep and fast-moving lows and in storms,
	// slightly stronger by day (boundary-layer mixing); direction wanders
	// slowly and veers as fronts pass.
	mix := 0.5 + 0.5*math.Cos(2*math.Pi*(hour-14)/24)
	w.WindMS = cl.WindBaseMS*(0.45+0.9*max(0, -a)+0.6*math.Abs(rate)+0.3*mix) + 7*storm
	w.WindDir = cl.PrevailingDir + 1.1*fbm1(p.sDir, t/dirS, 2, 0.5) + 0.35*rate
	w.GustMS, w.GustDir = w.WindMS, w.WindDir
	if gusts && p.tier >= 2 {
		oct, doct := 3, 2
		if p.tier >= 3 { // finer turbulence: one more octave each
			oct, doct = 4, 3
		}
		g := fbm1(p.sGust, t/gustS, oct, 0.55)
		w.GustMS = w.WindMS * max(0.3, 1+(0.4+0.4*storm)*g)
		w.GustDir = w.WindDir + 0.18*fbm1(p.sGdir, t/gustDirS, doct, 0.5)
	}

	// Radiation/advection fog: air near saturation, light wind, no heavy rain.
	w.Fog = smoothstep(0.95, 0.999, w.RH) * (1 - smoothstep(1.0, 4.5, w.WindMS)) * (1 - smoothstep(0.5, 4, precip))
	w.Cloud, w.PrecipMMH, w.Storm = cloud, precip, storm
	w.SnowFrac = snowFraction(w.TempC)
	return w
}

// snowFraction splits precipitation by air temperature: all snow at or below
// -0.5 C, all rain at or above +2.5 C (sleet in between), the usual range
// for a near-surface air temperature threshold.
func snowFraction(tc float64) float64 { return 1 - smoothstep(-0.5, 2.5, tc) }

// FogVisibilityM maps the wire fog value (0..1) to a visibility distance in
// meters: 20 km at 0, 50 m at 1, logarithmic in between.
func FogVisibilityM(fog float64) float64 { return 20000 * math.Pow(400, -clamp01(fog)) }
