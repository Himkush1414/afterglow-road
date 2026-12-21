class_name ToolSwing
extends RefCounted
## Tool swings one after another (14 §2): a swing lasts the held tool's
## swing_s (bare hands: the "hands" entry), its hit comes at the class's
## hit_s, and it costs the tool's stamina whether it hits or not. While
## `holding`, the next swing starts when one ends. With stamina empty
## (`tired` at the start of a swing) both times are tired_cycle_mult
## longer. Numbers: the "gathering" tuning (Q-253).

## A swing started; the holder pays `stamina`.
signal began(stamina: float)
## The swing reached its hit moment (once per swing).
signal hit

## Share of the time to the hit spent drawing back.
const DRAW_SHARE := 0.6

## Whether the swing action is held (the next swing follows).
var holding := false
var errors: PackedStringArray = []

var _cfg := {}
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
## back, y how far it is in the strike (each 0..1; y is 1 at the hit).
func motion(ahead_s := 0.0) -> Vector2:
	if not busy():
		return Vector2.ZERO
	var t := minf(_t + ahead_s, _cycle_s)
	var draw := _hit_s * DRAW_SHARE
	if t < draw:
		return Vector2(smoothstep(0.0, draw, t), 0.0)
	if t < _hit_s:
		var u := inverse_lerp(draw, _hit_s, t)
		return Vector2(1.0 - u * u, u * u)  # speeds up into the hit
	return Vector2(0.0, 1.0 - smoothstep(_hit_s, _cycle_s, t) if _cycle_s > _hit_s else 0.0)


## Starts swinging `tool` (null: bare hands) and holds; false while a
## swing is under way or when it does not swing.
func start(tool: ItemDef, tired: bool) -> bool:
	if busy() or not can_swing(tool):
		return false
	holding = true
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
