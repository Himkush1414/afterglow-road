class_name ViewKick
extends RefCounted
## Short pushes of the view: a tool striking something, a swing into the air,
## landing after a fall. Each push turns the view by up to a given angle and
## it comes back by itself (critically damped, so it never swings over and
## does not depend on the frame rate). The look angles are not touched, so the
## aim is where it was. Angles are x up, y left, z roll. Numbers: the optional
## "kick" object of the "camera" tuning; `strength` 0 switches it off.

var strength := 1.0
## The turn now, radians.
var angle := Vector3.ZERO

var _cfg := {}
var _speed := Vector3.ZERO


## Uses the "kick" object `cfg` (empty: no pushes).
func setup(cfg: Dictionary) -> void:
	_cfg = cfg


## Strength from the settings: the camera shake, none with reduced motion.
func apply_settings() -> void:
	var still := bool(Settings.get_value("access", "reduce_motion"))
	strength = (
		0.0 if still else clampf(float(Settings.get_value("gameplay", "camera_shake")), 0.0, 1.0)
	)


## Turns the view by at most `degrees` (x up, y left, z roll) and back.
func push(degrees: Vector3) -> void:
	if _cfg.is_empty() or strength <= 0.0:
		return
	# the highest point of x = v t e^(-r t) is v / (r e)
	_speed += degrees * (PI / 180.0) * strength * float(_cfg.rate) * exp(1.0)


## A tool swing came to its hit (PlayerTools.landed).
func on_swing(touched: Dictionary, _target: ToolTarget, _outcome: StringName) -> void:
	if not _cfg.is_empty():
		push(_vec(_cfg.miss_deg if touched.is_empty() else _cfg.hit_deg))


## Feet met the ground at `impact_ms` (PlayerMotor.landed).
func on_land(impact_ms: float, _damage_hp: float) -> void:
	if not _cfg.is_empty() and impact_ms > float(_cfg.land_from_ms):
		push(
			Vector3(-float(_cfg.land_deg_per_ms) * (impact_ms - float(_cfg.land_from_ms)), 0.0, 0.0)
		)


## Moves on by `delta` seconds; returns the turn to put after the look.
func advance(delta: float) -> Basis:
	if angle == Vector3.ZERO and _speed == Vector3.ZERO:
		return Basis.IDENTITY
	var rate := float(_cfg.rate)
	var fade := exp(-rate * delta)
	var slope := _speed + angle * rate
	angle = (angle + slope * delta) * fade
	_speed = (_speed - slope * rate * delta) * fade
	angle = angle.limit_length(deg_to_rad(float(_cfg.max_deg)))
	if angle.length() < 1e-5 and _speed.length() < 1e-4:
		angle = Vector3.ZERO
		_speed = Vector3.ZERO
	return Basis.from_euler(angle)


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
