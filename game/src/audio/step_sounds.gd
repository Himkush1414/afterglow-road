class_name StepSounds
extends RefCounted
## What a walker's feet sound like (19 §2.5): the ground's own steps, louder
## the faster one goes, splashes in shallow water, strokes when swimming, and
## landings. Numbers and event names: the "steps" object of the "audio" tuning.

const KEYS: Array[String] = [
	"events",
	"way",
	"wood",
	"water",
	"water_m",
	"swim",
	"swim_s",
	"splash",
	"land",
	"land_ms",
	"db",
	"crouch_db"
]
## Built floors: found buildings and the player's pieces.
const FLOORS := 0b110
const FLOOR_M := 0.3
## Pitch of a step at a run, against 1 at a walk.
const FAST_PITCH := 1.05

## Callable(pos) -> StringName: the ground layer there, &"" on a way.
var layer_at := func(_pos: Vector3) -> StringName: return &""

var _cfg := {}
var _motor: PlayerMotor
var _stroke_s := 0.0


func setup(cfg: Dictionary, motor: PlayerMotor) -> bool:
	_cfg = cfg if cfg.has_all(KEYS) else {}
	_motor = motor
	if _cfg.is_empty():
		return false
	motor.landed.connect(_on_landed)
	motor.swim_started.connect(func() -> void: Audio.play(StringName(_cfg.splash)))
	return true


## A foot came down at `speed` m/s.
func foot_down(speed: float) -> void:
	if not _cfg.is_empty():
		var fast := inverse_lerp(2.0, 6.0, speed)
		var pitch := lerpf(1.0, FAST_PITCH, clampf(fast, 0.0, 1.0))
		Audio.play(event_here(), Audio.NOWHERE, loudness(speed, _motor.crouched), pitch)


## The strokes of a swimmer who moves on by `delta` seconds.
func swim(delta: float) -> void:
	if _cfg.is_empty() or not _motor.is_swimming() or _motor.move.length() < 0.1:
		_stroke_s = 0.0
		return
	_stroke_s -= delta
	if _stroke_s <= 0.0:
		_stroke_s = float(_cfg.swim_s)
		Audio.play(StringName(_cfg.swim))


## dB of a step at `speed` m/s: "db" is a list of [m/s, dB] by rising speed.
func loudness(speed: float, crouched: bool) -> float:
	var row: Array = _cfg.db
	var out := float(row[0][1])
	for i in range(1, row.size()):
		var share := inverse_lerp(float(row[i - 1][0]), float(row[i][0]), speed)
		out = lerpf(out, float(row[i][1]), clampf(share, 0.0, 1.0))
	return out + (float(_cfg.crouch_db) if crouched else 0.0)


## The step event of the ground under the walker.
func event_here() -> StringName:
	if _motor.depth_m > float(_cfg.water_m):
		return StringName(_cfg.water)
	var pos := _motor.global_position
	var q := PhysicsRayQueryParameters3D.create(
		pos + Vector3.UP * FLOOR_M, pos + Vector3.DOWN * FLOOR_M, FLOORS
	)
	if not _motor.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return StringName(_cfg.wood)
	var layer: StringName = layer_at.call(pos)
	return StringName((_cfg.events as Dictionary).get(String(layer), _cfg.way))


func _on_landed(impact_ms: float, _damage_hp: float) -> void:
	if impact_ms < float(_cfg.land_ms):
		return
	var hard := clampf((impact_ms - float(_cfg.land_ms)) / 8.0, 0.0, 1.0)
	Audio.play(StringName(_cfg.land), Audio.NOWHERE, lerpf(-9.0, 0.0, hard))
	Audio.play(event_here())
