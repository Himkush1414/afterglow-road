class_name PlayerCamera
extends Camera3D
## The first-person view (10 §2 rules 2, 3, 11). Look yaw and pitch are
## owned here and change at render rate from the look intents; every
## rendered frame the camera (top_level, no physics interpolation of its
## own) is put at the motor's interpolated position plus the eye offset:
## the stable eye (standing or crouching height, blended), less the step
## smoothing offset, mixed toward the head bone's eye by the head-bob
## setting, moved forward when looking far down. The motor's move yaw is
## the yaw sampled at each physics tick. Numbers: the "camera" tuning group.

## Runs before the body rig, the mirror camera and everything that reads
## the camera's position in _process (10 §2 rule 11).
const PROCESS_PRIORITY := -30
const KEYS: Array[String] = [
	"stand_eye_m",
	"crouch_eye_m",
	"eye_blend_s",
	"head_eye_up_m",
	"head_eye_fwd_m",
	"pitch_min_deg",
	"pitch_max_deg",
	"low_pitch_deg",
	"low_pitch_shift_m",
	"near_m",
	"far_m",
	"fov_desktop_min_deg",
	"fov_desktop_max_deg",
	"fov_phone_min_deg",
	"fov_phone_max_deg",
	"mouse_rad_per_px",
	"stick_deg_s",
]

## The eye stays this far over the land, here and at these places around it.
const LAND_CLEAR_M := 0.3
const LAND_LOOK: Array[Vector3] = [
	Vector3.ZERO, Vector3(0.0, 0.0, -0.35), Vector3(-0.3, 0.0, -0.1), Vector3(0.3, 0.0, -0.1)
]

var errors: PackedStringArray = []
var motor: PlayerMotor
## Look angles in radians: yaw 0 faces −Z (turning left is positive),
## pitch positive looks up.
var yaw := 0.0
var pitch := 0.0
## Returns the head bone origin as an offset from the motor's interpolated
## position (built from local transforms) once the body rig exists; until
## then the head eye is the stable eye.
var head_offset := Callable()
## The eye this frame as an offset from the motor's interpolated position:
## no world-sized number, so camera-space drawing can use it (10 §2 rule 5).
var eye_offset := Vector3.ZERO
## Extra forward move of the eye along the view's heading, metres (the
## mirror screen's lean in).
var lean_m := 0.0
## Short pushes of the view (hits, landings).
var kick := ViewKick.new()
## Read the look intents from InputRouter in _process (off in tests).
var reads_input := true
## The point of the screen a finger rests on, or INF: what is there is meant
## then, not what is in the middle.
var aim := Vector2.INF

## Height of the land at engine x, z, or unset: the eye stays over it.
var land_at := Callable()
## The hollow places under the land, or null.
var caves: Caves

## Eye height while the player rests on the ground, metres; 0: on their feet.
var rest_eye_m := 0.0

var _cfg := {}
var _eye_m := 0.0
## How fast the eye sinks to rest and rises again (m/s); 0: as for crouching.
var _rest_ms := 0.0
## The pitch the gaze goes to by itself, and the seconds left for it.
var _gaze_pitch := 0.0
var _gaze_s := 0.0
var _head_bob := 0.0
## How far the view leans up or down with the slope now, radians.
var _slope := 0.0


## Follows `motor` with the "camera" tuning group; false with `errors`.
func setup(body: PlayerMotor, cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("camera: missing %s" % key)
	if body == null:
		errors.append("camera: no motor")
	if not errors.is_empty():
		return false
	motor = body
	_cfg = cfg
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = PROCESS_PRIORITY
	near = float(cfg.near_m)
	far = float(cfg.far_m)
	_eye_m = _eye_target()
	kick.setup(cfg.get("kick", {}))
	apply_settings()
	return true


## Field of view and head bob from the settings, within the platform range.
func apply_settings() -> void:
	var phone := OS.has_feature("mobile")
	var lo := float(_cfg.fov_phone_min_deg if phone else _cfg.fov_desktop_min_deg)
	var hi := float(_cfg.fov_phone_max_deg if phone else _cfg.fov_desktop_max_deg)
	fov = clampf(float(Settings.get_value("video", "fov")), lo, hi)
	kick.apply_settings()
	_head_bob = clampf(float(Settings.get_value("gameplay", "head_bob")), 0.0, 0.5)


## Lets the eye sink to `eye_m` above the ground at `speed_ms`; it rises
## again with that speed when rest_eye_m is set to 0.
func rest(eye_m: float, speed_ms: float) -> void:
	rest_eye_m = eye_m
	_rest_ms = speed_ms


## Lets the gaze go to `to_pitch` (radians) within `seconds`, unless the
## player looks elsewhere.
func gaze_to(to_pitch: float, seconds: float) -> void:
	_gaze_pitch = to_pitch
	_gaze_s = seconds


## Turns the view by `d` radians (x: yaw to the right, y: pitch up).
func look(d: Vector2) -> void:
	yaw = wrapf(yaw - d.x, -PI, PI)
	var lo := deg_to_rad(float(_cfg.pitch_min_deg))
	var hi := deg_to_rad(float(_cfg.pitch_max_deg))
	pitch = clampf(pitch + d.y, lo, hi)


## Where one points at things: ahead, or at the finger that rests on one.
func aim_dir() -> Vector3:
	return project_ray_normal(aim) if aim.is_finite() else -global_basis.z


func _process(delta: float) -> void:
	if motor == null:
		return
	if reads_input:
		var px := InputRouter.consume_look_delta() * float(_cfg.mouse_rad_per_px)
		var stick := InputRouter.look_rate() * deg_to_rad(float(_cfg.stick_deg_s)) * delta
		var turn := Vector2(px.x, -px.y) + Vector2(stick.x, -stick.y)
		if turn != Vector2.ZERO:
			_gaze_s = 0.0
		look(turn)
	if _gaze_s > 0.0:
		pitch = lerpf(pitch, _gaze_pitch, clampf(delta / _gaze_s * 2.0, 0.0, 1.0))
		_gaze_s -= delta
	update_view(delta)


## Places the camera for this rendered frame, `delta` seconds after the last.
func update_view(delta: float) -> void:
	var target := _eye_target()
	var rate := absf(float(_cfg.stand_eye_m) - float(_cfg.crouch_eye_m)) / float(_cfg.eye_blend_s)
	_eye_m = move_toward(_eye_m, target, (_rest_ms if _rest_ms > 0.0 else rate) * delta)
	if rest_eye_m <= 0.0 and _eye_m == target:
		_rest_ms = 0.0
	var base := motor.get_global_transform_interpolated().origin
	var f := Engine.get_physics_interpolation_fraction()
	var step := lerpf(motor.step_offset_prev_m, motor.step_offset_m, f)
	var flat := Basis(Vector3.UP, yaw)
	var stable := Vector3.UP * (_eye_m - step)
	var eye := stable
	if head_offset.is_valid():
		var head: Vector3 = head_offset.call()
		var head_eye := (
			head + flat * Vector3(0.0, float(_cfg.head_eye_up_m), -float(_cfg.head_eye_fwd_m))
		)
		eye = stable.lerp(head_eye, _head_bob)
	eye_offset = eye + flat * Vector3(0.0, 0.0, -low_pitch_shift_m() - lean_m)
	var lo := deg_to_rad(float(_cfg.pitch_min_deg))
	var hi := deg_to_rad(float(_cfg.pitch_max_deg))
	var tilt := clampf(pitch + _lean_with_slope(delta), lo, hi)
	eye_offset.y += _lift_over_land(base + eye_offset, flat)
	var turn := flat * Basis(Vector3.RIGHT, tilt) * kick.advance(delta)
	global_transform = Transform3D(turn, base + eye_offset)
	motor.yaw = yaw


## The view follows a slope: up it looks up, down it looks down, by a share of
## its angle and slowly, so that uneven ground does not make it nod. None with
## reduced motion or without the "slope" numbers.
func _lean_with_slope(delta: float) -> float:
	var cfg: Dictionary = _cfg.get("slope", {})
	if cfg.is_empty() or bool(Settings.get_value("access", "reduce_motion")):
		_slope = 0.0
		return 0.0
	var most := deg_to_rad(float(cfg.max_deg))
	var want := 0.0
	if not motor.is_swimming() and rest_eye_m <= 0.0:
		want = clampf(motor.grade * float(cfg.share), -most, most)
	_slope = lerpf(want, _slope, exp(-delta / maxf(float(cfg.follow_s), 0.01)))
	return _slope


## How much higher an eye at `eye` must be to stay over the land around it.
func _lift_over_land(eye: Vector3, flat: Basis) -> float:
	if not land_at.is_valid() or (caves != null and caves.home(eye) == eye):
		return 0.0
	var need := 0.0
	for off: Vector3 in LAND_LOOK:
		var at := eye + flat * off
		need = maxf(need, float(land_at.call(at.x, at.z)) + LAND_CLEAR_M - eye.y)
	return need


## Forward shift when looking down past low_pitch_deg, so the chest is seen
## and not entered (10 §2 rule 3).
func low_pitch_shift_m() -> float:
	var below := deg_to_rad(float(_cfg.low_pitch_deg)) - pitch
	if below <= 0.0:
		return 0.0
	var span := -deg_to_rad(float(_cfg.low_pitch_deg))
	return float(_cfg.low_pitch_shift_m) * below / span


## Eye height now in use above the capsule base, metres.
func eye_height_m() -> float:
	return _eye_m


func _eye_target() -> float:
	if rest_eye_m > 0.0:
		return rest_eye_m
	return float(_cfg.crouch_eye_m if motor.crouched else _cfg.stand_eye_m)
