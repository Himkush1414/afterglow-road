class_name TreeShake
extends Node
## Shakes a standing tree when a tool strikes it (06 §A5.2): a short damped
## swing across the hitter's view, strongest in the crown, drawn by the tree
## shader (tree_shake_offset in tree_wind.gdshaderinc) from two globals. One
## tree at a time; the next strike takes over. Numbers: the optional "shake"
## object of the "felling" tuning; without it nothing moves.

const KEYS: Array[String] = ["move_m", "ref_radius_m", "hz", "damping"]
## Thin trunks move at most this much more than the reference, thick ones at
## least this share of it.
const MAX_SHARE := 2.5
const MIN_SHARE := 0.5
## The blow goes across the trunk (right to left for the hitter), turned this
## far from straight away: a push straight away could not be seen.
const ACROSS := -PI / 3.0
## Below this share of the first swing the tree stands still.
const STILL := 0.01

var _cfg := {}
var _dir := Vector2.ZERO
var _t := -1.0


## Uses the "shake" tuning `cfg`; false (no shaking) when a key is missing.
func setup(cfg: Dictionary) -> bool:
	_cfg = {}
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	return true


## Shakes the tree whose foot is at engine position `foot`, with a trunk of
## `radius` metres, struck by a hitter who sees it toward `away` (x, z).
func strike(foot: Vector3, away: Vector2, radius: float) -> void:
	if _cfg.is_empty():
		return
	var share := clampf(float(_cfg.ref_radius_m) / maxf(radius, 0.01), MIN_SHARE, MAX_SHARE)
	_dir = away.normalized().rotated(ACROSS) * float(_cfg.move_m) * share
	_t = 0.0
	RenderingServer.global_shader_parameter_set(&"tree_shake_at", Vector2(foot.x, foot.z))


## How far the trunk at chest height stands off `seconds` after a strike, as a
## share of the full move.
func swing_at(seconds: float) -> float:
	return exp(-float(_cfg.damping) * seconds) * sin(TAU * float(_cfg.hz) * seconds)


## Whether a tree shakes now.
func busy() -> bool:
	return _t >= 0.0


func _process(delta: float) -> void:
	if not busy():
		return
	_t += delta
	var move := _dir * swing_at(_t)
	if exp(-float(_cfg.damping) * _t) < STILL:
		_t = -1.0
		move = Vector2.ZERO
	RenderingServer.global_shader_parameter_set(&"tree_shake_move", move)
