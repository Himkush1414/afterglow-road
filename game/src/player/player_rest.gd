class_name PlayerRest
extends RefCounted
## Resting anywhere on the ground: holding the crouch action sits down,
## holding it again lies down and lets the gaze rise to the sky. Moving,
## jumping or a short press of it gets up. Numbers: the "rest" tuning group;
## without it there is no resting.

enum Pose { UP, SIT, LIE }

const KEYS: Array[String] = [
	"hold_s", "sit_eye_m", "lie_eye_m", "eye_ms", "lie_pitch_deg", "lie_pitch_s"
]

var pose := Pose.UP

var _cfg := {}
var _cam: PlayerCamera
## How long the action is held; negative until it was let go once more.
var _held_s := 0.0


## Works on the view `cam` with the tuning group `cfg`.
func setup(cam: PlayerCamera, cfg: Dictionary) -> void:
	_cam = cam
	_cfg = cfg if KEYS.all(func(k: String) -> bool: return cfg.has(k)) else {}


func resting() -> bool:
	return pose != Pose.UP


## One tick of `tick_s`: `held` is the crouch action, `leaves` a wish to move
## or jump, `can` whether the player stands on firm, dry ground. True while
## resting.
func update(held: bool, leaves: bool, can: bool, tick_s: float) -> bool:
	if _cfg.is_empty():
		return false
	var before := _held_s
	if not held:
		_held_s = 0.0
	elif before >= 0.0:
		_held_s = before + tick_s
	if resting() and (leaves or not can or (not held and before > 0.0)):
		_take(Pose.UP)
		_held_s = -1.0 if held else 0.0
	elif can and not leaves and _held_s >= float(_cfg.hold_s):
		_held_s = -1.0
		if pose != Pose.LIE:
			_take(Pose.LIE if pose == Pose.SIT else Pose.SIT)
	return resting()


func _take(to: Pose) -> void:
	var from := pose
	pose = to
	match to:
		Pose.UP:
			_cam.rest_eye_m = 0.0
			if from == Pose.LIE:
				_cam.gaze_to(0.0, float(_cfg.lie_pitch_s) * 0.5)
		Pose.SIT:
			_cam.rest(float(_cfg.sit_eye_m), float(_cfg.eye_ms))
		Pose.LIE:
			_cam.rest(float(_cfg.lie_eye_m), float(_cfg.eye_ms))
			_cam.gaze_to(deg_to_rad(float(_cfg.lie_pitch_deg)), float(_cfg.lie_pitch_s))
