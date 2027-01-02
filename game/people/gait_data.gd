class_name GaitData
extends RefCounted
## Measured human walking and running, and what the near rig derives from it.
##
## Source of the joint curves: Fukuchi, Fukuchi & Duarte 2018 (overground
## walking, 24 young adults, mean height 1.711 m) and 2017 (treadmill running,
## 39 runners, mean height 1.758 m), as Fourier fits per speed.
##
## p is the share of the stride since the foot in question touched down.
## Curves are in degrees: thigh and shank from the vertical, positive with the
## lower end ahead; foot pitch positive with the toes up; pelvis obliquity and
## rotation positive with this leg's side up / forward.

const HARMONICS: int = 6
const TERMS: int = 13   # mean, six cosine, six sine terms
const WALK_SPEED: PackedFloat64Array = [0.8, 1.3, 1.8]
const RUN_SPEED: PackedFloat64Array = [2.5, 3.5, 4.5]
## Leg length (hip to ankle) of the subjects, m: 0.47 of their height.
const LEG: float = 0.804

enum Walk { THIGH, SHANK, FOOT_PITCH, KNEE, ANKLE, HIP, HIP_ADDUCTION, PELVIS_TILT, PELVIS_OBLIQUITY, PELVIS_ROTATION }
enum Run { HIP, KNEE, ANKLE }

## One row per speed, three rows per signal.
const WALK: PackedFloat64Array = [
	2.62, 16.39, -2.39, -0.32, 0.26, -0.30, 0.09, -3.55, -2.88, 1.77, -0.06, 0.13, 0.11,   # thigh from vertical
	4.07, 19.73, -3.61, -0.73, -0.18, -0.34, 0.04, -2.87, -1.43, 1.76, -0.06, 0.16, 0.06,
	3.93, 23.11, -3.67, -0.69, -0.35, -0.27, 0.07, -2.00, -0.06, 1.73, -0.31, 0.03, -0.10,
	-13.09, 18.51, 11.29, 0.18, 0.04, 0.39, -0.15, 17.80, -5.20, -3.84, -0.29, -0.49, -0.29,   # shank from vertical
	-16.52, 21.16, 12.50, 1.25, 0.95, 0.45, -0.05, 19.29, -6.47, -3.23, -0.58, -0.72, -0.25,
	-17.49, 24.64, 11.96, 0.81, 1.20, 0.44, -0.10, 18.57, -8.66, -2.52, -0.08, -0.64, -0.07,
	-9.38, 13.58, 13.67, -3.28, 1.19, 1.54, -0.25, 18.24, -10.35, -5.08, 1.39, -1.59, -0.35,   # foot pitch
	-13.18, 18.54, 14.73, -2.59, 2.93, 0.82, 0.20, 23.02, -12.99, -3.55, 0.24, -1.88, 0.31,
	-13.61, 23.94, 12.87, -2.73, 4.14, 0.35, 0.69, 22.64, -16.20, -1.46, -0.30, -1.53, 0.65,
	15.71, -2.12, -13.68, -0.50, 0.22, -0.68, 0.24, -21.35, 2.32, 5.61, 0.23, 0.62, 0.40,   # knee flexion
	20.58, -1.43, -16.11, -1.99, -1.12, -0.79, 0.09, -22.17, 5.04, 4.99, 0.52, 0.87, 0.31,
	21.42, -1.53, -15.63, -1.50, -1.55, -0.71, 0.16, -20.57, 8.61, 4.25, -0.23, 0.67, -0.03,
	3.45, -4.71, 1.39, -3.91, 1.12, 0.85, -0.12, 2.07, -5.44, -0.61, 1.50, -1.02, 0.04,   # ankle dorsiflexion
	3.02, -2.08, 0.94, -4.10, 1.78, 0.08, 0.25, 4.76, -6.69, 0.24, 0.42, -1.10, 0.53,
	3.45, -0.01, -0.75, -3.52, 2.46, -0.20, 0.78, 4.82, -7.43, 1.51, -0.65, -0.80, 0.55,
	12.59, 16.35, -1.68, -0.34, 0.33, -0.29, 0.11, -3.69, -2.60, 1.72, -0.14, 0.11, 0.15,   # hip flexion
	14.64, 19.72, -3.00, -0.72, -0.05, -0.33, -0.06, -2.86, -1.65, 1.72, -0.11, 0.14, 0.06,
	15.52, 23.09, -3.27, -0.69, -0.14, -0.28, -0.01, -2.14, -0.78, 1.78, -0.14, 0.06, -0.11,
	1.25, 0.47, 0.39, -1.45, -0.04, -0.13, -0.06, 4.53, -0.67, -0.16, 0.15, -0.08, -0.06,   # hip adduction
	0.67, 0.85, -0.43, -1.76, -0.02, -0.11, -0.07, 4.79, -0.77, 0.14, 0.01, -0.32, -0.07,
	-0.52, 0.62, -1.54, -2.27, -0.07, -0.03, -0.03, 5.02, -1.29, 0.33, -0.02, -0.23, -0.06,
	9.97, -0.04, 0.70, -0.02, 0.07, 0.01, 0.02, -0.14, 0.28, -0.05, -0.08, -0.02, 0.04,   # pelvis tilt
	10.57, -0.01, 0.61, 0.02, 0.13, 0.01, -0.10, 0.01, -0.22, -0.04, -0.05, -0.01, 0.00,
	11.59, -0.02, 0.40, 0.00, 0.21, -0.01, -0.08, -0.14, -0.72, 0.04, 0.18, 0.03, -0.00,
	-0.03, 2.13, 0.01, -1.07, -0.00, -0.13, -0.01, 2.48, 0.03, 0.01, 0.02, 0.03, -0.00,   # pelvis obliquity
	0.04, 2.74, 0.03, -1.41, -0.01, -0.09, -0.01, 3.38, 0.03, 0.02, 0.00, -0.15, 0.00,
	-0.18, 3.10, -0.01, -1.61, 0.03, -0.03, 0.01, 4.42, 0.01, 0.12, 0.02, -0.12, -0.00,
	-0.12, 3.43, 0.02, 0.23, -0.01, 0.29, -0.01, 3.21, -0.10, -0.20, -0.03, 0.23, 0.00,   # pelvis rotation
	0.05, 5.17, 0.05, 0.82, 0.01, 0.32, 0.01, 2.46, -0.02, -0.40, 0.02, 0.34, 0.03,
	0.29, 7.33, 0.00, 1.64, -0.03, 0.20, -0.01, 3.79, 0.00, -0.34, 0.04, 0.35, 0.04,
]
const RUN: PackedFloat64Array = [
	21.51, 18.75, -5.35, -2.20, 0.18, -0.23, 0.13, -10.55, 1.38, 0.91, -0.10, -0.08, 0.03,   # hip flexion
	24.13, 22.89, -5.92, -2.81, -0.07, -0.42, 0.05, -15.81, 2.02, 1.63, -0.90, 0.02, -0.06,
	25.69, 26.46, -6.09, -3.14, -0.48, -0.51, -0.03, -20.48, 2.15, 2.11, -1.44, 0.18, -0.03,
	43.89, -10.43, -17.79, -3.65, -0.98, -0.61, 0.04, -25.23, 16.72, 1.17, 0.92, 0.11, -0.02,   # knee flexion
	49.17, -15.08, -16.30, -5.02, -0.98, -0.82, -0.07, -31.93, 20.15, 1.18, 0.34, 0.52, -0.20,
	53.43, -18.13, -14.43, -6.15, -1.18, -0.66, -0.25, -36.55, 21.39, 1.21, -0.45, 0.91, -0.21,
	0.52, 11.35, -9.37, -0.99, 0.86, -0.37, 0.19, 6.97, 2.35, -3.31, -0.62, -0.44, -0.37,   # ankle dorsiflexion
	-1.11, 13.52, -8.55, -2.49, 1.85, -0.28, 0.13, 5.44, 4.08, -4.37, -1.94, 0.27, -0.74,
	-4.03, 14.79, -7.86, -3.82, 1.58, 0.57, -0.36, 4.19, 5.16, -4.24, -3.28, 0.67, -0.56,
]
## The runners' hip angle includes the pelvis' forward tilt. Taking this much
## off leaves the foot flat in mid-stance at all three speeds.
const RUN_TILT: float = 10.0

## Contacts and pelvis path at the six speeds, in leg lengths and shares of the
## stride. Stride and stance share are measured, but the two fastest runs leave
## the ground 0.010 and 0.046 of a stride early: a leg that ends the stance
## straight would unbend its ankle too fast. The rest is fitted so that a
## leg solved from hip to planted foot repeats the measured thigh, knee and
## ankle angles. The pelvis is REST_ANKLE + 1 high on a straight leg.
enum Fit {
	STRIDE, STANCE,
	AHEAD,             # flat ankle ahead of the body at touchdown
	Z_C, Z_S,          # pelvis fore-aft: cos, sin of 4 pi p
	H, H_C, H_S,       # pelvis height: mean, cos, sin of 4 pi p
	H_C2, H_S2,        # and of 8 pi p
	FLAT, RISE, ROLL,  # sole flat; heel starts to rise; measured pitch in full
	COUNT,
}
const REST_ANKLE: float = 0.085
const FITTED: PackedFloat64Array = [
	1.26, 0.638, 0.3023, -0.0298, 0.0118, 1.0705, -0.0102, 0.0024, -0.0009, -0.0011, 0.16, 0.35, 0.548,   # 0.8 m/s
	1.62, 0.603, 0.3938, -0.0066, 0.0099, 1.0602, -0.0185, -0.001, -0.0001, 0.0002, 0.1, 0.35, 0.5213,   # 1.3 m/s
	1.93, 0.568, 0.4686, 0.0041, -0.0014, 1.0478, -0.0284, -0.0029, 0.0009, 0.0017, 0.1, 0.35, 0.5067,   # 1.8 m/s
	2.25, 0.396, 0.3443, 0.0011, 0.002, 1.0449, 0.0099, -0.0283, -0.0057, 0.0077, 0.1, 0.1655, 0.3155,   # 2.5 m/s
	2.98, 0.345, 0.4751, 0.0081, 0.0031, 1.0306, -0.0171, -0.022, -0.0057, 0.0129, 0.1, 0.1523, 0.25,   # 3.5 m/s
	3.56, 0.285, 0.5147, 0.0137, 0.0, 1.0209, -0.0217, -0.0158, -0.0082, 0.0115, 0.1, 0.131, 0.2,   # 4.5 m/s
]
const ROWS: int = 6
const SAMPLES: int = 96

static var _legs := PackedVector3Array()


## Value of row [param k] of a curve table at [param p] of the stride.
static func evaluate(table: PackedFloat64Array, signal_id: int, k: int, p: float) -> float:
	var o: int = (signal_id * 3 + k) * TERMS
	var sum: float = table[o]
	for n: int in range(1, HARMONICS + 1):
		sum += table[o + n] * cos(TAU * n * p) + table[o + HARMONICS + n] * sin(TAU * n * p)
	return sum


## Measured angle at any speed: the parabola through the three measured
## speeds, held beyond the slowest and the fastest.
static func walk(signal_id: Walk, speed: float, p: float) -> float:
	return _between(WALK, WALK_SPEED, signal_id, speed, p)


static func run(signal_id: Run, speed: float, p: float) -> float:
	return _between(RUN, RUN_SPEED, signal_id, speed, p)


static func _between(table: PackedFloat64Array, speeds: PackedFloat64Array, signal_id: int, speed: float, p: float) -> float:
	var v: float = clampf(speed, speeds[0], speeds[2])
	var sum: float = 0.0
	for k: int in 3:
		var i: int = (k + 1) % 3
		var j: int = (k + 2) % 3
		sum += evaluate(table, signal_id, k, p) * (v - speeds[i]) * (v - speeds[j]) / ((speeds[k] - speeds[i]) * (speeds[k] - speeds[j]))
	return sum


## Position between the six speeds: 0..2 walking, 3..5 running. Walking gives
## way to running between 2.1 and 2.5 m/s, on the subjects' scale.
static func row_for(speed: float) -> float:
	if speed < 1.8:
		return maxf(0.0, (speed - 0.8) * 2.0)
	if speed < 2.5:
		return 2.0 + smoothstep(2.1, 2.5, speed)
	return minf(5.0, speed + 0.5)


## Fills [param out] (Fit.COUNT values) for a position from [method row_for].
static func fitted(row: float, out: PackedFloat32Array) -> void:
	var k: int = clampi(int(row), 0, ROWS - 2)
	var w: float = row - k
	var o: int = k * Fit.COUNT
	for i: int in Fit.COUNT:
		out[i] = lerpf(FITTED[o + i], FITTED[o + Fit.COUNT + i], w)


## Ankle ahead of (x) and below (y) the hip in leg lengths, and the foot's
## pitch in radians, toes up (z).
static func leg(row: float, p: float) -> Vector3:
	if _legs.is_empty():
		_legs = _bake()
	var k: int = clampi(int(row), 0, ROWS - 2)
	var at: float = p * SAMPLES
	var i: int = clampi(int(at), 0, SAMPLES - 1)
	var o: int = k * (SAMPLES + 1) + i
	var slow: Vector3 = _legs[o].lerp(_legs[o + 1], at - i)
	return slow.lerp(_legs[o + SAMPLES + 1].lerp(_legs[o + SAMPLES + 2], at - i), row - k)


static func _bake() -> PackedVector3Array:
	var out := PackedVector3Array()
	for row: int in ROWS:
		for i: int in SAMPLES + 1:
			var p: float = float(i) / SAMPLES
			var thigh: float
			var shank: float
			var pitch: float
			if row < 3:
				thigh = evaluate(WALK, Walk.THIGH, row, p)
				shank = evaluate(WALK, Walk.SHANK, row, p)
				pitch = evaluate(WALK, Walk.FOOT_PITCH, row, p)
			else:
				thigh = evaluate(RUN, Run.HIP, row - 3, p) - RUN_TILT
				shank = thigh - evaluate(RUN, Run.KNEE, row - 3, p)
				pitch = shank + evaluate(RUN, Run.ANKLE, row - 3, p)
			var a: float = deg_to_rad(thigh)
			var b: float = deg_to_rad(shank)
			# The rigs' thigh is 0.505 of the leg.
			out.append(Vector3(0.505 * sin(a) + 0.495 * sin(b), 0.505 * cos(a) + 0.495 * cos(b), deg_to_rad(pitch)))
	return out
