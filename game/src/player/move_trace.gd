class_name MoveTrace
extends RefCounted
## Tells the log why a player who asks to move stands still: one line once
## the body has not moved for STILL_S while movement was asked for, one when
## it moves again. After arm() (the start, the end of a pause) the first
## movement input is logged with the time it took, so input that never
## arrived can be told from a body that is held.

## Asked to move for this long without moving: stalled, seconds.
const STILL_S := 0.5
## Less than this per tick is standing still, metres.
const STILL_M := 0.001

## Gives a log line.
var write: Callable = func(line: String) -> void: Log.info("move", line)

var _armed_s := 0.0  # seconds since arm(); -1 once the first input came
var _still_s := 0.0
var _last := Vector3.INF


## Waits for the next first movement input.
func arm() -> void:
	_armed_s = 0.0
	_still_s = 0.0
	_last = Vector3.INF


## One physics tick: whether movement is `wanted`, where the body is, and
## `why` (-> String), asked for only when a stall is reported.
func tick(delta: float, wanted: bool, at: Vector3, why: Callable) -> void:
	if _armed_s >= 0.0:
		_armed_s += delta
		if wanted:
			write.call("first input after %.1f s" % _armed_s)
			_armed_s = -1.0
	var moved := _last != Vector3.INF and _last.distance_to(at) >= STILL_M
	_last = at
	if wanted and not moved:
		var before := _still_s
		_still_s += delta
		if before < STILL_S and _still_s >= STILL_S:
			write.call("asked to move but standing still: %s" % why.call())
		return
	if _still_s >= STILL_S:
		write.call("%s after %.1f s" % ["moving again" if moved else "input ended", _still_s])
	_still_s = 0.0


## What can hold the body of `motor` or keep input from it, as text.
static func state_of(motor: PlayerMotor) -> String:
	var window := motor.get_window()
	var focus := motor.get_viewport().gui_get_focus_owner()
	var hits := PackedStringArray()
	for i in motor.get_slide_collision_count():
		var hit := motor.get_slide_collision(i)
		var body := hit.get_collider() as Node
		hits.append("%s %.2v" % [body.name if body else &"?", hit.get_normal()])
	var parts := {
		"wish": "%.2v" % motor.move,
		"speed": "%.2f" % motor.target_velocity().length(),
		"velocity": "%.2v" % motor.velocity,
		"at": "%.1v" % motor.global_position,
		"state": PlayerMotor.State.find_key(motor.state),
		"floor": motor.is_on_floor(),
		"wall": motor.is_on_wall(),
		"touches": ", ".join(hits),
		"crouched": motor.crouched,
		"load": "%.2f" % motor.load_ratio,
		"water": "%.2f" % motor.depth_m,
		"ui": UiState.Mode.find_key(UiState.mode),
		"window": window != null and window.has_focus(),
		"control": focus.name if focus else &"-",
		"fps": Engine.get_frames_per_second(),
	}
	var out := PackedStringArray()
	for key: String in parts:
		out.append("%s=%s" % [key, parts[key]])
	return " ".join(out)
