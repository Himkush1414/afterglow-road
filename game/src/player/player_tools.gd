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
## A swing came to its hit: what it touched (ToolHit.cast, {} for nothing),
## the target on it or null, and the outcome (ToolUse).
signal landed(touched: Dictionary, target: ToolTarget, outcome: StringName)

var use := ToolUse.new()
var swing := ToolSwing.new()
var hit := ToolHit.new()
var errors: PackedStringArray = []
## Whether a swing now would strike a target the held tool works on (for the
## reticle; refreshed each physics tick).
var in_reach := false
## What the target in reach is and its life left (ToolTarget.about), {} for
## none; refreshed with in_reach.
var aimed_at := {}
## Where a held swing tool is in the view.
var view := ToolView.new()

## Bow, sling and spear.
var arms: PlayerWeapons
## Fishing rod.
var rod: PlayerFishing

var _p: Player
var _hinted := false
var _shown := false  # `view` has its numbers
## The point the swing under way strikes, in the view; INF: none.
var _contact := Vector3.INF
var _struck := false  # the hit came: the tool stays at that point
var _space: PhysicsDirectSpaceState3D = null


func _init(player: Player) -> void:
	_p = player
	arms = PlayerWeapons.new(player)
	rod = PlayerFishing.new(player)
	swing.began.connect(_on_began)
	swing.hit.connect(_on_hit)


## Uses the "gathering" tuning `cfg`; false with `errors` (no swings then).
func setup(cfg: Dictionary) -> bool:
	var ok := use.setup(cfg) and swing.setup(cfg)
	errors = use.errors
	hit.setup(cfg)
	rod.setup(ContentDB.tuning("fishing"))
	_shown = view.setup(ContentDB.tuning("hands").get("tool_view", {}))
	return ok


## Primary pressed: starts swinging what the right hand holds; false when
## it does not swing or a swing is under way.
func press() -> bool:
	return rod.press() or arms.press() or swing.start(_held(), _tired())


## Whether what the right hand holds swings.
func can_swing() -> bool:
	return swing.can_swing(_held())


## Whether a primary press now would strike what the held tool works on.
func can_strike() -> bool:
	return in_reach and not _p.placing()


## What a swing now would strike (`aimed_at`) unless an item is being placed.
func target_info() -> Dictionary:
	return aimed_at if can_strike() else {}


## Primary let go: the swing under way is the last.
func release() -> void:
	swing.holding = false
	arms.release()
	rod.release()


## The held item changed: no more swings.
func cancel() -> void:
	swing.cancel()
	arms.cancel()
	rod.cancel()


## Advances the swings by `delta` (a physics tick) in `space`.
func tick(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	_space = space
	swing.tick(delta, _tired())
	rod.tick(delta)
	_choose_view()
	var bent := is_instance_valid(arms.look) and arms.drawing
	view.pulled = arms.look.pull_m if bent else 0.0
	_p.hands.place_left(_supports())
	var touched := _aimed() if _p.held_stack != null and can_swing() else {}
	in_reach = _strikes(touched)
	aimed_at = ToolTarget.of(touched.collider).about.call() if in_reach else {}
	if not swing.busy():
		_struck = false
	if not _struck:
		_contact = Vector3.INF
		if touched.has("point"):
			_contact = _p.cam.global_transform.affine_inverse() * (touched.point as Vector3)
		swing.stopped = _contact.is_finite()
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
		broke(s)
	return out


## The held tool `s` is used up: it leaves its slot or the hands.
func broke(s: ItemStack) -> void:
	_p.message.emit("msg.tool_broke", {"item": _p.tr(s.def.name_key)})
	if _p.held_slot >= 0:
		_p.inventory.remove(_p.held_slot, s.n)
	else:
		_p.release_held()


## The swing's motion for this rendered frame (between physics ticks).
func motion() -> Vector2:
	if rod.holds_rod():
		return rod.motion()
	if arms.armed():
		return arms.motion()
	return swing.motion(_ahead_s())


## How long ago the last physics tick was.
static func _ahead_s() -> float:
	return Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second


## Where the right hand is in the view while it holds a swing tool, so that
## the tool's edge meets what the swing strikes, or draws a bow; null: held
## like other items; false: it is free (the bow is in the left hand).
func hand_in_view() -> Variant:
	if not _in_view():
		return null
	if not _p.hands.held_in_left:
		return _hand_at(_grip(), false, true)
	return _hand_at(view.support(_grip()), false, false) if view.pulled > 0.0 else false


## The same for the left hand: on the handle below the right one, or with the
## bow; null: it has something of its own or stays as it is.
func support_in_view() -> Variant:
	if _p.hands.held_in_left:
		return _hand_at(_grip(), true, true) if _in_view() else null
	return _hand_at(view.support(_grip()), true, false) if _supports() else null


## The bone of the `left` or right hand that closes round a handle at `at`
## from the side of its forearm; `holds`: the held item turns with it.
func _hand_at(at: Transform3D, left: bool, holds: bool) -> Transform3D:
	var offset := _p.hands.offset(_p.hands.held_pose)
	var elbow := ToolView.ELBOW
	if left:
		offset = PlayerHands.mirror_x(offset)
		elbow.x = -elbow.x
	var hand := offset.affine_inverse()
	var turn := ToolView.hand_turn(at, hand, elbow)
	if holds:
		_p.hands.turn_held(turn)
	return at * Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * hand


## Shows the poses of what is held now.
func _choose_view() -> void:
	view.choose(_view_name(), swing.stroke % 2 == 1)


## Whether what is held has its place in the view.
func _in_view() -> bool:
	_choose_view()  # it may have changed since the last physics tick
	return (
		_shown
		and _p.held_stack != null
		and _p.hands.held != null
		and (_works() or view.has_own(_view_name()))
	)


## Whether the held tool swings, shoots or fishes.
func _works() -> bool:
	return can_swing() or arms.shoots() or rod.holds_rod()


## Whose poses the held item has: at work its own or those of its tool class,
## else the first of its id, tool class and held pose that has some.
func _view_name() -> StringName:
	var d := _held()
	if d == null:
		return &""
	var tool_class := d.tool.tool_class if d.tool != null else &""
	if _works():
		return d.id if view.has_own(d.id) else tool_class
	for name: StringName in [d.id, tool_class, d.held_pose]:
		if view.has_own(name):
			return name
	return &""


## Whether the left hand holds the handle too.
func _supports() -> bool:
	return view.has_support() and _p.hands.held_left == null and _in_view()


func _grip() -> Transform3D:
	view.edge = _p.hands.held_edge
	var back := 0.0 if rod.holds_rod() or arms.armed() else swing.reached(_ahead_s())
	return view.grip(motion(), _contact, back)


func _held() -> ItemDef:
	return _p.held_stack.def if _p.held_stack != null else null


func _tired() -> bool:
	return _p.stamina != null and _p.stamina.value <= 0.0


func _on_began(stamina: float) -> void:
	_struck = false
	if _p.stamina != null:
		_p.stamina.spend(stamina)


func _on_hit() -> void:
	if _space == null or _p.cam == null:
		return
	_struck = true
	var touched := _aimed()
	swing.stopped = not touched.is_empty()
	var target := ToolTarget.of(touched.get("collider"))
	var eye := _p.cam.global_transform
	var out := strike(target, eye.origin)
	landed.emit(touched, target if is_instance_valid(target) else null, out)
	var arc := use.arc_deg(_held())
	if arc <= 0.0 or out == ToolUse.BROKE:
		return
	# a blade that sweeps meets every animal on its way
	for other in hit.sweep(_space, eye, arc):
		var beside := ToolTarget.of(other.collider)
		if beside != null and beside != target and beside.tool_class == ToolUse.HUNT:
			out = strike(beside, eye.origin)
			landed.emit(other, beside, out)
			if out == ToolUse.BROKE:
				return


## What a swing now would touch (ToolHit.cast).
func _aimed() -> Dictionary:
	if _space == null or _p.cam == null:
		return {}
	return hit.cast(_space, _p.cam.global_position, -_p.cam.global_basis.z)


func _strikes(touched: Dictionary) -> bool:
	var t := ToolTarget.of(touched.get("collider"))
	return t != null and use.power(_held(), t.tool_class, t.min_tier) > 0.0
