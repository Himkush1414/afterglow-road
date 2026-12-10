class_name SafeGround
extends RefCounted
## The last safe position for Unstuck (10 §9): every `sample_s` real seconds
## the player's feet position is kept when the player stands grounded,
## outdoors, outside every player structure, not in water, on a floor slope
## of at most `max_slope_deg`, with `head_m` of head room and no terrain
## steeper than `steep_deg` within `steep_clear_m`.

const FIELDS := [
	"sample_s",
	"max_slope_deg",
	"head_m",
	"steep_deg",
	"steep_clear_m",
	"cooldown_s",
	"damage_wait_s"
]
## Finite-difference step for the terrain slope, metres.
const PROBE_M := 0.25
## Directions checked around the position for steep terrain.
const RAYS := 8

## The last safe position (world coordinates); INF: none yet.
var pos := Vector3.INF
var errors: PackedStringArray = []

var _cfg := {}
var _since := 0.0


## Reads the "unstuck" tuning; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for f: String in FIELDS:
		if not (cfg.get(f) is float or cfg.get(f) is int):
			errors.append("unstuck: missing %s" % f)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


func is_configured() -> bool:
	return not _cfg.is_empty()


func has_pos() -> bool:
	return pos.is_finite()


func head_m() -> float:
	return float(_cfg.get("head_m", 0.0))


## Real seconds between two uses of Unstuck.
func cooldown_s() -> float:
	return float(_cfg.get("cooldown_s", INF))


## Real seconds after taking damage during which Unstuck is refused.
func damage_wait_s() -> float:
	return float(_cfg.get("damage_wait_s", INF))


## Counts `delta` real seconds; true when a sample is due (then restarts):
## every tick until there is a safe position (a fresh spawn may not touch
## the floor in its first frame), then every `sample_s`.
func due(delta: float) -> bool:
	if not is_configured():
		return false
	_since += delta
	if _since < float(_cfg.sample_s) and has_pos():
		return false
	_since = 0.0
	return true


## True when the conditions `c` allow a safe position: grounded, depth_m,
## floor_normal (ZERO: no floor), head_clear, outdoors, in_structure,
## steep_near.
func accepts(c: Dictionary) -> bool:
	if not (c.get("grounded", false) and c.get("head_clear", false) and c.get("outdoors", false)):
		return false
	if c.get("in_structure", true) or c.get("steep_near", true):
		return false
	if float(c.get("depth_m", 0.0)) > 0.0:
		return false
	var n: Vector3 = c.get("floor_normal", Vector3.ZERO)
	if n.is_zero_approx():
		return false
	return rad_to_deg(n.normalized().angle_to(Vector3.UP)) <= float(_cfg.max_slope_deg) + 1e-4


## Keeps `at` when the conditions `c` allow it; true when kept.
func consider(at: Vector3, c: Dictionary) -> bool:
	if not accepts(c):
		return false
	pos = at
	return true


## True when the ground (`height_at(x, z) -> float`) is steeper than
## `steep_deg` at `at` or anywhere on rings of half and full `steep_clear_m`.
func steep_near(height_at: Callable, at: Vector3) -> bool:
	var r := float(_cfg.steep_clear_m)
	var limit := tan(deg_to_rad(float(_cfg.steep_deg)))
	var points: Array[Vector2] = [Vector2(at.x, at.z)]
	for i in RAYS:
		var dir := Vector2.from_angle(TAU * i / RAYS)
		points.append(Vector2(at.x, at.z) + dir * r * 0.5)
		points.append(Vector2(at.x, at.z) + dir * r)
	for p in points:
		var dx := (
			float(height_at.call(p.x + PROBE_M, p.y)) - float(height_at.call(p.x - PROBE_M, p.y))
		)
		var dz := (
			float(height_at.call(p.x, p.y + PROBE_M)) - float(height_at.call(p.x, p.y - PROBE_M))
		)
		if Vector2(dx, dz).length() / (2.0 * PROBE_M) > limit:
			return true
	return false
