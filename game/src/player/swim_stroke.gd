class_name SwimStroke
extends RefCounted
## Where the hands of a swimmer are in the first-person view: a breaststroke
## that goes with the speed (arms forward, a wide pull back, hands together
## under the chin, forward again), and small treading circles on the spot.
## View space: x right, y up, z back, metres. The hand's bone points to the
## fingers (+Y), its palm looks along +Z.

## Key places of the right hand over one stroke: [share of the stroke, wrist,
## where the fingers point, where the back of the hand looks].
const STROKE := [
	[0.0, Vector3(0.09, -0.17, -0.56), Vector3(-0.15, 0.42, -1.0), Vector3(0.0, 1.0, 0.0)],
	[0.18, Vector3(0.22, -0.19, -0.54), Vector3(0.12, 0.36, -1.0), Vector3(-0.45, 0.9, 0.0)],
	[0.45, Vector3(0.46, -0.27, -0.33), Vector3(0.2, 0.05, -0.95), Vector3(-0.35, 0.6, -0.75)],
	[0.62, Vector3(0.24, -0.35, -0.27), Vector3(-0.65, 0.25, -0.85), Vector3(0.6, 0.75, 0.0)],
	[0.78, Vector3(0.09, -0.27, -0.34), Vector3(-0.35, 0.45, -1.0), Vector3(0.35, 0.95, 0.0)],
]
const TREAD := Vector3(0.31, -0.3, -0.42)
const TREAD_R := Vector3(0.09, 0.025, 0.05)
const TREAD_HZ := 0.55
## Strokes a second at the lowest and at the full pace.
const PACE_HZ := Vector2(0.42, 0.72)
const FULL_MS := 2.0
## Below this speed a swimmer only treads water.
const STILL_MS := 0.35
const RISE_S := 0.45

## 0..1: how far the arms are in the water at all, and how much of it is the
## stroke instead of treading.
var amount := 0.0
var stroke := 0.0
## Where the stroke and the treading circle are, 0..1.
var phase := 0.0
var circle := 0.0


func advance(dt: float, swims: bool, speed_ms: float) -> void:
	amount = move_toward(amount, 1.0 if swims else 0.0, dt / RISE_S)
	var goes := swims and speed_ms > STILL_MS
	stroke = move_toward(stroke, 1.0 if goes else 0.0, dt / RISE_S)
	var pace := clampf(speed_ms / FULL_MS, 0.0, 1.0)
	phase = fposmod(phase + dt * lerpf(PACE_HZ.x, PACE_HZ.y, pace), 1.0) if stroke > 0.0 else 0.0
	circle = fposmod(circle + dt * TREAD_HZ, 1.0)


## The hand's place now; `side` 1 the right one, -1 the left one.
func hand(side: float) -> Transform3D:
	var treads := _tread()
	var at := treads.interpolate_with(_pull(phase), smoothstep(0.0, 1.0, stroke))
	if side > 0.0:
		return at
	# the mirrored hand: its palm looks down too, so x is turned, not mirrored
	var y := at.basis.y * Vector3(-1.0, 1.0, 1.0)
	var z := at.basis.z * Vector3(-1.0, 1.0, 1.0)
	return Transform3D(Basis(y.cross(z), y, z), at.origin * Vector3(-1.0, 1.0, 1.0))


func _tread() -> Transform3D:
	var a := circle * TAU
	var off := Vector3(cos(a), sin(a * 2.0), sin(a)) * TREAD_R
	return _frame(TREAD + off, Vector3(-0.4, 0.28, -1.0), Vector3(0.25 * cos(a), 1.0, 0.0))


## The stroke at share `t`, smooth through its keys.
static func _pull(t: float) -> Transform3D:
	var n := STROKE.size()
	var i := n - 1
	while i > 0 and float(STROKE[i][0]) > t:
		i -= 1
	var from := float(STROKE[i][0])
	var to := float(STROKE[(i + 1) % n][0]) if i + 1 < n else 1.0
	var w := clampf((t - from) / (to - from), 0.0, 1.0)
	var v: Array[Vector3] = []
	for part: int in [1, 2, 3]:
		var p: Array[Vector3] = []
		for k: int in [-1, 0, 1, 2]:
			p.append(STROKE[posmod(i + k, n)][part])
		v.append(p[1].cubic_interpolate(p[2], p[0], p[3], w))
	return _frame(v[0], v[1], v[2])


## A hand at `at`, fingers toward `fingers`, its back toward `back`.
static func _frame(at: Vector3, fingers: Vector3, back: Vector3) -> Transform3D:
	var y := fingers.normalized()
	var z := -(back - y * back.dot(y)).normalized()  # the palm
	return Transform3D(Basis(y.cross(z), y, z), at)
