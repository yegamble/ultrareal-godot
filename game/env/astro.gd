class_name Astro
extends RefCounted
## Solar / lunar geometry and atmospheric transmittance (pure functions).
##
## Conventions: +X east, -Z north, +Y up. Returned directions point from the
## observer TOWARDS the body.

const DEG: float = PI / 180.0
const SYNODIC_MONTH_D: float = 29.530589
## Day-of-year offset of a reference new moon (2026-01-18 ~ day 18).
const NEW_MOON_REF_DOY: float = 18.0

# Sea-level scattering coefficients (1/m) and scale heights (m).
const BETA_R: Vector3 = Vector3(5.802e-6, 13.558e-6, 33.1e-6)
const BETA_M: float = 3.996e-6 * 1.11 # Mie extinction (scattering / 0.9)
const BETA_OZONE: Vector3 = Vector3(0.650e-6, 1.881e-6, 0.085e-6) # absorption at ~25 km
const H_R: float = 7994.0
const H_M: float = 1200.0
const H_OZONE: float = 8000.0 # effective column height for the ozone layer


## Solar declination in radians (Cooper's approximation).
static func solar_declination(day_of_year: float) -> float:
	return -23.44 * DEG * cos(TAU / 365.0 * (day_of_year + 10.0))


## Direction to a body with declination [param decl] at hour angle [param hour_angle] (radians).
static func equatorial_to_dir(decl: float, hour_angle: float, latitude_deg: float) -> Vector3:
	var lat: float = latitude_deg * DEG
	var east: float = -cos(decl) * sin(hour_angle)
	var north: float = sin(decl) * cos(lat) - cos(decl) * cos(hour_angle) * sin(lat)
	var up: float = sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(hour_angle)
	return Vector3(east, up, -north).normalized()


## Sun direction for local solar time [param time_of_day_h] (12 = solar noon).
static func sun_direction(time_of_day_h: float, day_of_year: float, latitude_deg: float) -> Vector3:
	var h: float = (time_of_day_h - 12.0) * 15.0 * DEG
	return equatorial_to_dir(solar_declination(day_of_year), h, latitude_deg)


## Moon phase 0..1 (0 new, 0.5 full).
static func moon_phase(day_of_year: float, time_of_day_h: float) -> float:
	var d: float = day_of_year + time_of_day_h / 24.0 - NEW_MOON_REF_DOY
	return fposmod(d / SYNODIC_MONTH_D, 1.0)


## Approximate moon direction: lags the sun by the phase angle in hour angle,
## declination follows the ecliptic offset by the phase. Good to a few degrees,
## which is plenty for lighting.
static func moon_direction(time_of_day_h: float, day_of_year: float, latitude_deg: float) -> Vector3:
	var phase: float = moon_phase(day_of_year, time_of_day_h)
	var h: float = (time_of_day_h - 12.0) * 15.0 * DEG - phase * TAU
	var decl: float = -23.44 * DEG * cos(TAU / 365.0 * (day_of_year + 10.0) + phase * TAU)
	return equatorial_to_dir(decl, h, latitude_deg)


## Rotation of the celestial sphere (for stars) at a given time and latitude.
static func sky_rotation(time_of_day_h: float, day_of_year: float, latitude_deg: float) -> Basis:
	var lat: float = latitude_deg * DEG
	var pole := Vector3(0.0, sin(lat), -cos(lat)).normalized()
	var sidereal: float = (time_of_day_h / 24.0 + day_of_year / 365.2422) * TAU
	return Basis(pole, -sidereal)


## Relative optical air mass (Kasten & Young 1989); large but finite below the horizon.
static func air_mass(elevation_rad: float) -> float:
	var e_deg: float = maxf(elevation_rad / DEG, -2.0)
	return 1.0 / (sin(maxf(e_deg, 0.0) * DEG) + 0.50572 * pow(maxf(e_deg + 6.07995, 0.1), -1.6364))


## Direct-beam transmittance of a clear atmosphere for a body at [param dir]
## (Rayleigh + Mie + ozone extinction along the air-mass-scaled vertical column).
## [param turbidity] scales the aerosol (Mie) load; humid/hazy air is higher.
static func transmittance(dir: Vector3, turbidity: float = 1.0) -> Color:
	var elev: float = asin(clampf(dir.y, -1.0, 1.0))
	var m: float = air_mass(elev)
	var tau: Vector3 = BETA_R * H_R + Vector3.ONE * (BETA_M * H_M * turbidity) + BETA_OZONE * H_OZONE
	var t: Vector3 = Vector3(exp(-tau.x * m), exp(-tau.y * m), exp(-tau.z * m))
	return Color(t.x, t.y, t.z)


## Global (direct + diffuse) horizontal irradiance under cloud cover
## [param n] (0..1) relative to the clear sky: Kasten & Czeplak (1980),
## G/G_clear = 1 - 0.75 n^3.4 (full overcast lets about a quarter through).
static func cloud_global(n: float) -> float:
	return 1.0 - 0.75 * pow(clampf(n, 0.0, 1.0), 3.4)


## Diffuse share of the global irradiance under cloud cover [param n]:
## Kasten & Czeplak (1980), D/G = 0.3 + 0.7 n^2 (0.3 clear, 1.0 overcast).
static func cloud_diffuse_share(n: float) -> float:
	var c: float = clampf(n, 0.0, 1.0)
	return 0.3 + 0.7 * c * c


## Direct-beam factor of a body under cloud cover [param n], relative to the
## clear sky: B/B_clear = (G/G_clear) (1 - D/G) / (1 - 0.3). 1 when clear,
## 0 under full overcast (an optically thick deck passes no direct beam).
static func cloud_direct(n: float) -> float:
	return cloud_global(n) * (1.0 - cloud_diffuse_share(n)) / 0.7


## Diffuse (sky) irradiance under cloud cover [param n] relative to the clear
## sky: D/D_clear = (G/G_clear) (D/G) / 0.3. Rises under broken cloud (bright
## cloud sides) and falls to ~0.83 under full overcast.
static func cloud_diffuse(n: float) -> float:
	return cloud_global(n) * cloud_diffuse_share(n) / 0.3


## Light state for the directional lights. Physically motivated: the sun's colour
## and intensity come from [method transmittance]; the horizon fade covers the
## finite solar disc; clouds remove the direct beam per [method cloud_direct]
## (Kasten & Czeplak), so an overcast sky casts no hard shadows.
static func light_state(sun_dir: Vector3, moon_dir: Vector3, phase: float, cloud_cover: float, turbidity: float) -> Dictionary:
	var t_sun: Color = transmittance(sun_dir, turbidity)
	var sun_horizon: float = smoothstep(-0.0145, 0.02, sun_dir.y) # disc radius ~0.27 deg + refraction
	var cloud_att: float = cloud_direct(cloud_cover)
	var lum: float = t_sun.r * 0.2126 + t_sun.g * 0.7152 + t_sun.b * 0.0722
	var sun_color: Color = Color(t_sun.r, t_sun.g, t_sun.b) / maxf(lum, 1e-4)
	# Single-scattering transmittance over-saturates low sun (no multiple
	# scattering / forward-scattered skylight in the beam): compress chroma by
	# 35% (artistic) and keep channels <= 2.
	sun_color = Color(1, 1, 1).lerp(sun_color, 0.65)
	sun_color = Color(minf(sun_color.r, 2.0), minf(sun_color.g, 2.0), minf(sun_color.b, 2.0))
	var sun_energy: float = 3.2 * lum * sun_horizon * cloud_att
	# Moon: reflected sunlight, ~1/400000 of the sun in reality; scaled up for
	# perception (artistic), and by illuminated fraction.
	var illum: float = 0.5 * (1.0 - cos(phase * TAU))
	var t_moon: Color = transmittance(moon_dir, turbidity)
	var moon_lum: float = t_moon.r * 0.2126 + t_moon.g * 0.7152 + t_moon.b * 0.0722
	var moon_horizon: float = smoothstep(-0.01, 0.03, moon_dir.y)
	var night: float = 1.0 - smoothstep(-0.12, 0.0, sun_dir.y) # sun > ~7 deg below horizon
	var moon_energy: float = 0.11 * illum * moon_lum * moon_horizon * cloud_att * night
	var twilight: float = smoothstep(-0.2, 0.1, sun_dir.y) # civil..nautical twilight
	return {
		"sun_energy": sun_energy,
		"sun_color": sun_color,
		"sun_visible": sun_energy > 0.001,
		"moon_energy": moon_energy,
		"moon_color": Color(0.62, 0.72, 1.0).lerp(Color(1.0, 0.75, 0.55), 1.0 - clampf(moon_lum * 1.3, 0.0, 1.0)),
		"moon_visible": moon_energy > 0.0005,
		"night": night,
		"twilight": twilight,
		"moon_illumination": illum,
		"cloud_diffuse": cloud_diffuse(cloud_cover),
	}
