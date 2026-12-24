class_name ViewSway
extends RefCounted
## How held things move against the view, so that they have weight: they lag
## behind when the view turns, swing along with the steps, drop a little in
## the air and rise and fall with the breath. Numbers: the optional "sway"
## object of the "hands" tuning. Reduced motion leaves only the breath.

## A foot came down while going at `speed` m/s: the lowest point of the swing.
signal foot_down(speed: float)

## Turn of the view that moves the lag no further (rad/s).
const FASTEST := 12.0
## Slower than this one stands (m/s).
const GOING_MS := 0.4

var _cfg := {}
var _lag := Vector2.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _known := false
var _step := 0.0
var _walk := 0.0
var _fall := 0.0
var _breath := 0.0


## Uses the "sway" object `cfg` (empty: things stand still in the view).
func setup(cfg: Dictionary) -> void:
	_cfg = cfg


## Moves on by `delta` seconds with the view at `yaw` and `pitch` (radians),
## the walker's velocity `v` and whether it stands `on_ground`; returns the
## move of held things in the view (x right, y up, z back).
func advance(delta: float, yaw: float, pitch: float, v: Vector3, on_ground: bool) -> Transform3D:
	if _cfg.is_empty() or delta <= 0.0:
		return Transform3D.IDENTITY
	var turn := Vector2(wrapf(yaw - _yaw, -PI, PI), pitch - _pitch) / delta
	if not _known:
		turn = Vector2.ZERO
		_known = true
	_yaw = yaw
	_pitch = pitch
	var still := bool(Settings.get_value("access", "reduce_motion"))
	var keep := exp(-float(_cfg.rate) * delta)
	var want := Vector2.ZERO if still else turn.limit_length(FASTEST) * float(_cfg.lag_s)
	_lag = want.lerp(_lag, keep)
	var speed := Vector2(v.x, v.z).length()
	var walking := clampf(speed / float(_cfg.full_ms), 0.0, 1.0) if on_ground and not still else 0.0
	_walk = lerpf(walking, _walk, keep)
	# Two steps make a stride; it grows with the speed.
	var stride := float(_cfg.stride_m) + float(_cfg.get("stride_per_ms", 0.0)) * speed
	var next := _step + speed * delta / stride * TAU
	if on_ground and speed > GOING_MS and floori(next / PI) != floori(_step / PI):
		foot_down.emit(speed)
	_step = fmod(next, TAU)
	var falling := 0.0 if on_ground or still else clampf(v.y * float(_cfg.fall_m_per_ms), -1.0, 1.0)
	_fall = lerpf(clampf(falling, -float(_cfg.fall_max_m), float(_cfg.fall_max_m)), _fall, keep)
	_breath = fmod(_breath + delta / float(_cfg.breath_s) * TAU, TAU)
	var bob: Array = _cfg.bob_m
	var at := Vector3(
		sin(_step) * float(bob[0]) * _walk,
		-absf(cos(_step)) * float(bob[1]) * _walk + sin(_breath) * float(_cfg.breath_m) - _fall,
		0.0
	)
	# behind the turn: a view turning left leaves things on the right
	var back := Vector2(_lag.x, -_lag.y) * float(_cfg.lag_m_per_rad)
	at += Vector3(back.x, back.y, 0.0)
	var tilt := Basis.from_euler(
		Vector3(-_lag.y, -_lag.x, -_lag.x * 0.5 + sin(_step) * 0.02 * _walk)
	)
	return Transform3D(tilt, at)
