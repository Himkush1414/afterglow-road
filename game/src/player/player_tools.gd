class_name PlayerTools
extends RefCounted
## The player's tool swings (14 §2, Q-253, Q-254). Primary with bare hands
## or a swing tool held starts swinging (ToolSwing; each swing pays its
## stamina, slower with stamina empty); letting go ends after the swing.
## At the hit moment a sphere from the eye (ToolHit) finds a ToolTarget and
## ToolUse.resolve decides: a wrong tool clacks (`wrong_tool`), says what
## the target needs and, once per session, gives the hint; a tool that
## breaks leaves its slot or the hands with a message.

## A swing hit a target with the wrong tool (the clack).
signal wrong_tool

var use := ToolUse.new()
var swing := ToolSwing.new()
var hit := ToolHit.new()
var errors: PackedStringArray = []
## Whether a swing now would strike a target the held tool works on (for the
## reticle; refreshed each physics tick).
var in_reach := false

var _p: Player
var _hinted := false
var _space: PhysicsDirectSpaceState3D = null


func _init(player: Player) -> void:
	_p = player
	swing.began.connect(_on_began)
	swing.hit.connect(_on_hit)


## Uses the "gathering" tuning `cfg`; false with `errors` (no swings then).
func setup(cfg: Dictionary) -> bool:
	var ok := use.setup(cfg) and swing.setup(cfg)
	errors = use.errors
	hit.setup(cfg)
	return ok


## Primary pressed: starts swinging what the right hand holds; false when
## it does not swing or a swing is under way.
func press() -> bool:
	return swing.start(_held(), _tired())


## Whether what the right hand holds swings.
func can_swing() -> bool:
	return swing.can_swing(_held())


## Whether a primary press now would strike what the held tool works on.
func can_strike() -> bool:
	return in_reach and not _p.placing()


## Primary let go: the swing under way is the last.
func release() -> void:
	swing.holding = false


## The held item changed: no more swings.
func cancel() -> void:
	swing.cancel()


## Advances the swings by `delta` (a physics tick) in `space`.
func tick(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	_space = space
	swing.tick(delta, _tired())
	in_reach = _p.held_stack != null and can_swing() and _strikes(_aimed())
	_space = null


## Resolves a hit on `target` (null: nothing) from the eye at `from` with
## the held stack and reacts to the outcome; returns it (ToolUse.MISS ...
## BROKE).
func strike(target: ToolTarget, from := Vector3.ZERO) -> StringName:
	var s := _p.held_stack
	var out := use.resolve(s, target, from)
	if out == ToolUse.WRONG:
		wrong_tool.emit()
		_p.message.emit("msg.wrong_tool", {"tool": _p.tr("tool." + String(target.tool_class))})
		if not _hinted:
			_hinted = true
			_p.message.emit("hint.wrong_tool", {})
	elif out == ToolUse.BROKE:
		_p.message.emit("msg.tool_broke", {"item": _p.tr(s.def.name_key)})
		if _p.held_slot >= 0:
			_p.inventory.remove(_p.held_slot, s.n)
		else:
			_p.release_held()
	return out


## The swing's motion for this rendered frame (between physics ticks).
func motion() -> Vector2:
	var tick_s := 1.0 / Engine.physics_ticks_per_second
	return swing.motion(Engine.get_physics_interpolation_fraction() * tick_s)


func _held() -> ItemDef:
	return _p.held_stack.def if _p.held_stack != null else null


func _tired() -> bool:
	return _p.stamina != null and _p.stamina.value <= 0.0


func _on_began(stamina: float) -> void:
	if _p.stamina != null:
		_p.stamina.spend(stamina)


func _on_hit() -> void:
	if _space == null or _p.cam == null:
		return
	strike(ToolTarget.of(_aimed().get("collider")), _p.cam.global_position)


## What a swing now would touch (ToolHit.cast).
func _aimed() -> Dictionary:
	if _space == null or _p.cam == null:
		return {}
	return hit.cast(_space, _p.cam.global_position, -_p.cam.global_basis.z)


func _strikes(touched: Dictionary) -> bool:
	var t := ToolTarget.of(touched.get("collider"))
	return t != null and use.power(_held(), t.tool_class, t.min_tier) > 0.0
