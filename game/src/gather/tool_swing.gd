class_name ToolSwing
extends RefCounted
## Tool swings one after another (14 §2): a swing lasts the held tool's
## swing_s (bare hands: the "hands" entry), its hit comes at the class's
## hit_s, and it costs the tool's stamina whether it hits or not. While
## `holding`, the next swing starts when one ends. With stamina empty
## (`tired` at the start of a swing) both times are tired_cycle_mult
## longer. The hand draws back, speeds up into the hit, and then either
## stops on what it struck (`stopped`) or swings on past it, before it comes
## back. Numbers: the "gathering" tuning (Q-253), the shape in its optional
## "swing" object.

## A swing started; the holder pays `stamina`.
signal began(stamina: float)
## The swing reached its hit moment (once per swing).
signal hit

## Shape of a swing without the "swing" object: the share of the time to the
## hit spent drawing back, the stop on what was struck (s), how far past the
## strike a miss swings on (0..1) and how long that takes (s).
const SHAPE := {"draw_share": 0.6, "stop_s": 0.0, "follow": 0.0, "follow_s": 0.0}
## The stop or the swing on never takes more than this share of the time after
## the hit, so that the hand is back in time.
const AFTER_SHARE := 0.45

## Whether the swing strikes something solid and stops there.
var stopped := false
## Whether the swing action is held (the next swing follows).
var holding := false
## How many swings came before this one without a pause (a blade goes back the
## other way on every second one).
var stroke := 0
var errors: PackedStringArray = []

var _cfg := {}
var _shape := SHAPE
var _tool: ItemDef = null
var _t := -1.0
var _cycle_s := 0.0
var _hit_s := 0.0
var _hit_done := false


## Uses the "gathering" tuning `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	var rules := ToolUse.new()
	var ok := rules.setup(cfg)
	errors = rules.errors
	_cfg = cfg if ok else {}
	_shape = SHAPE.merged(cfg.get("swing", {}), true)
	return ok


## Whether `tool` swings: bare hands (null) or a tool of a class with a
## hit time.
func can_swing(tool: ItemDef) -> bool:
	if _cfg.is_empty():
		return false
	if tool == null:
		return true
	return tool.tool != null and (_cfg.hit_s as Dictionary).has(String(tool.tool.tool_class))


## Whether a swing is under way.
func busy() -> bool:
	return _t >= 0.0


## How the hand moves, `ahead_s` after the last tick: x how far it is drawn
## back (0..1), y how far it is in the strike (1 at the hit, more while a miss
## swings on, at most 2).
func motion(ahead_s := 0.0) -> Vector2:
	if not busy():
		return Vector2.ZERO
	var t := minf(_t + ahead_s, _cycle_s)
	var draw := _hit_s * float(_shape.draw_share)
	if t < draw:
		# quick at first, then it hangs at the top
		var d := 1.0 - t / draw
		return Vector2(smoothstep(0.0, 1.0, 1.0 - d * d), 0.0)
	if t < _hit_s:
		var u := inverse_lerp(draw, _hit_s, t)
		return Vector2(1.0 - u * u, u * u)  # speeds up into the hit
	var after := _cycle_s - _hit_s
	if after <= 0.0:
		return Vector2.ZERO
	var wait := minf(float(_shape.stop_s if stopped else _shape.follow_s), after * AFTER_SHARE)
	var far := 1.0 if stopped else 1.0 + float(_shape.follow)
	if t < _hit_s + wait:
		var on := (t - _hit_s) / wait
		return Vector2(0.0, lerpf(1.0, far, 1.0 - (1.0 - on) * (1.0 - on)))
	if wait <= 0.0:
		far = 1.0
	return Vector2(0.0, far * (1.0 - smoothstep(_hit_s + wait, _cycle_s, t)))


## How far the strike went (as motion().y) once the hand is on its way back,
## `ahead_s` after the last tick; 0 before that.
func reached(ahead_s := 0.0) -> float:
	var after := _cycle_s - _hit_s
	if not busy() or after <= 0.0:
		return 0.0
	var wait := minf(float(_shape.stop_s if stopped else _shape.follow_s), after * AFTER_SHARE)
	if _t + ahead_s < _hit_s + wait:
		return 0.0
	return 1.0 if stopped or wait <= 0.0 else 1.0 + float(_shape.follow)


## Starts swinging `tool` (null: bare hands) and holds; false while a
## swing is under way or when it does not swing.
func start(tool: ItemDef, tired: bool) -> bool:
	if busy() or not can_swing(tool):
		return false
	holding = true
	stroke = 0
	_begin(tool, tired, 0.0)
	return true


## Ends the swings at once (the tool left the hand).
func cancel() -> void:
	holding = false
	_t = -1.0


## Advances by `delta` seconds; `tired`: stamina is empty now.
func tick(delta: float, tired: bool) -> void:
	if not busy():
		return
	_t += delta
	if not _hit_done and _t >= _hit_s:
		_hit_done = true
		hit.emit()
	if _t < _cycle_s:
		return
	var over := _t - _cycle_s
	_t = -1.0
	if holding:
		stroke += 1
		_begin(_tool, tired, over)


func _begin(tool: ItemDef, tired: bool, t: float) -> void:
	_tool = tool
	var hands: Dictionary = _cfg.hands
	var mult := float(_cfg.tired_cycle_mult) if tired else 1.0
	var stamina := float(hands.stamina)
	if tool == null:
		_cycle_s = float(hands.swing_s) * mult
		_hit_s = float(hands.hit_s) * mult
	else:
		_cycle_s = tool.tool.swing_s * mult
		_hit_s = float(_cfg.hit_s[String(tool.tool.tool_class)]) * mult
		stamina = tool.tool.stamina
	_hit_s = minf(_hit_s, _cycle_s)
	_t = t
	_hit_done = false
	began.emit(stamina)
