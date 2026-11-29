class_name Player
extends Node3D
## One player (03 §6 "Players"): builds the motor, camera, body, hands,
## stamina, inventory (its load drives the motor) and the focus Interactor
## (run from the camera each tick) from
## the content's tuning and customization data, and each physics tick
## (before the motor) turns the intents into the motor's
## wishes (18 §3.2): move, view yaw, walk, jump press and hold, crouch and
## sprint. `crouch` toggles; `crouch_hold` holds, or toggles with the
## controls setting toggle_crouch; `sprint` holds, or toggles with
## toggle_sprint (a toggled sprint ends when the move input stops).
## `reads_input` off: the owner sets the motor's wishes (tests, cutscenes).

## A message for the HUD (a ui.csv key such as "msg.no_room").
signal message(key: String)

## Before the motor's own physics tick.
const PHYSICS_PRIORITY := -10

var motor: PlayerMotor
var cam: PlayerCamera
var body: PlayerBody
var hands: PlayerHands
var stamina: PlayerStamina
var interactor: Interactor
var inventory := Inventory.new()
## The stack in the right hand and its inventory slot (-1: not from the
## inventory), or null.
var held_stack: ItemStack
var held_slot := -1
var errors: PackedStringArray = []
var reads_input := true

var _crouch_latched := false
var _crouch_hold_latched := false
var _sprint_latched := false
## Intents held at the last apply_intents (press edges).
var _was := {}
## The loose item a reach is going for.
var _taking: WorldItem


func _init() -> void:
	process_physics_priority = PHYSICS_PRIORITY


## Builds the parts with appearance `look` (already validated) and the
## customization data `cust`; false with `errors`.
func setup(look: Dictionary, cust: Dictionary) -> bool:
	errors.clear()
	var scenes: Dictionary = cust.get("body_scenes", {})
	var scene := load(String(scenes.get(look.get("body", ""), ""))) as PackedScene
	var clips := load(String(cust.get("clip_library", ""))) as AnimationLibrary
	if scene == null or clips == null:
		errors.append("player: body scene or clip library missing")
		return false
	motor = PlayerMotor.new()
	add_child(motor)
	cam = PlayerCamera.new()
	add_child(cam)
	body = PlayerBody.new()
	add_child(body)
	hands = PlayerHands.new()
	add_child(hands)
	stamina = PlayerStamina.new()
	add_child(stamina)
	interactor = Interactor.new()
	add_child(interactor)
	var movement := ContentDB.tuning("movement")
	if not motor.setup(movement) or not cam.setup(motor, ContentDB.tuning("camera")):
		errors.append_array(motor.errors + cam.errors)
		return false
	var ok := body.setup(
		motor,
		cam,
		scene,
		clips,
		movement,
		ContentDB.tuning("body"),
		cust.get("head_segments", []),
		cust.get("head_meshes", [])
	)
	if not ok:
		errors.append_array(body.errors)
		return false
	return _setup_helpers(look, cust)


## Stamina, focus, inventory, appearance and hands, after the body exists.
func _setup_helpers(look: Dictionary, cust: Dictionary) -> bool:
	var assist := float(Settings.get_value("controls", "aim_assist"))
	var ok := stamina.setup(motor, ContentDB.tuning("stamina"))
	ok = ok and interactor.setup(ContentDB.tuning("interaction"), OS.has_feature("mobile"), assist)
	ok = ok and inventory.setup(ContentDB.tuning("inventory"))
	if not ok:
		errors.append_array(stamina.errors + interactor.errors + inventory.errors)
		return false
	inventory.changed.connect(_on_inventory_changed)
	inventory.changed.connect(_check_held)
	interactor.exclude = [motor.get_rid()]
	for m: String in body.apply_appearance(look, cust):
		Log.warn("appearance", "missing %s" % m)
	if not _attach_hands():
		return false
	body.rig_changed.connect(_attach_hands)
	return true


## The movement rules follow the carried load (12 §5, 10 §4.1).
func _on_inventory_changed() -> void:
	motor.load_ratio = inventory.load_ratio()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)


func _on_intent(intent: StringName, kind: StringName) -> void:
	if not reads_input:
		return
	if intent == &"interact" and kind == &"tap":
		take_focused()
	elif intent == &"interact" and kind == &"hold":
		take_focused(true)
	elif kind == &"press" and String(intent).begins_with("belt_"):
		match intent:
			&"belt_next":
				step_belt(1)
			&"belt_prev":
				step_belt(-1)
			_:
				select_belt(int(String(intent).trim_prefix("belt_")) - 1)


## Selects belt slot `n` (12 §5): its item goes into the right hand;
## selecting the held slot again empties the hands. An item held from the
## world keeps the hands busy ("hands full").
func select_belt(n: int) -> void:
	if n < 0 or n >= inventory.belt_slots:
		return
	if n == held_slot:
		release_held()
		return
	if held_stack != null and held_slot < 0:
		message.emit("msg.hands_full")
		return
	var s: ItemStack = inventory.slots[n]
	if s == null:
		release_held()
		return
	hold_stack(s, n)


## Steps the held belt slot by `dir` (wrapping).
func step_belt(dir: int) -> void:
	var count := inventory.belt_slots
	if count <= 0:
		return
	var from := held_slot if held_slot >= 0 else (-1 if dir > 0 else count)
	select_belt(posmod(from + dir, count))


## Puts `stack` (from inventory slot `slot`, or -1) in the right hand with
## its held pose; false when the hands refuse the pose.
func hold_stack(stack: ItemStack, slot: int) -> bool:
	release_held()
	var pose := String(stack.def.held_pose)
	if not (ContentDB.tuning("hands").get("held_offsets", {}) as Dictionary).has(pose):
		pose = "small_1h"
	var visual := WorldItem.visual_of(stack.def)
	if not hands.hold(visual, pose):
		visual.free()
		errors.append_array(hands.errors)
		return false
	held_stack = stack
	held_slot = slot
	return true


## Empties the right hand (the held stack stays where it is).
func release_held() -> void:
	var visual := hands.release() if hands else null
	if visual != null:
		visual.queue_free()
	held_stack = null
	held_slot = -1


## Lets go when the held slot no longer holds the held stack.
func _check_held() -> void:
	if held_slot >= 0 and inventory.slots[held_slot] != held_stack:
		release_held()


## Starts taking the focused loose item (12 §3): the hand reaches, and at
## contact the stack goes into the inventory ("Take"; a remainder that does
## not fit goes to empty hands) or, with `into_hands`, into the hands
## ("Take in hands", up to the hold limit). False when nothing takeable is
## focused, a reach is running, the load forbids it or the hands are full.
func take_focused(into_hands := false) -> bool:
	var it := interactor.focused if interactor else null
	if it == null or not it.get_parent() is WorldItem or hands.is_reaching():
		return false
	if into_hands and hands.held != null:
		message.emit("msg.hands_full")
		return false
	if not into_hands and not motor.can_pick_up():
		message.emit("msg.too_heavy")
		return false
	_taking = it.get_parent() as WorldItem
	if not hands.reach(_taking.global_position):
		_taking = null
		return false
	hands.reached.connect(_finish_take.bind(into_hands), CONNECT_ONE_SHOT)
	return true


func _finish_take(into_hands: bool) -> void:
	var w := _taking
	_taking = null
	if not is_instance_valid(w) or w.is_queued_for_deletion():
		message.emit("msg.gone")
		return
	if into_hands:
		if hands.held != null:
			message.emit("msg.hands_full")
		elif w.stack.weight_kg() > float(ContentDB.tuning("handling").get("hold_max_kg", INF)):
			message.emit("msg.too_heavy")
		elif hold_stack(w.stack, -1):
			w.queue_free()
		return
	match inventory.take(w.stack, hands.held == null):
		Inventory.Take.STORED:
			w.queue_free()
		Inventory.Take.IN_HANDS:
			if hold_stack(w.stack, -1):  # what did not fit goes to the empty hands
				w.queue_free()
		Inventory.Take.NO_ROOM:
			message.emit("msg.no_room")


func _attach_hands() -> bool:
	if not hands.setup(body.skeleton, ContentDB.tuning("hands")):
		errors.append_array(hands.errors)
		return false
	return true


func _physics_process(_delta: float) -> void:
	if reads_input and motor != null:
		apply_intents()
	if interactor != null and interactor.reach_m > 0.0:
		update_focus()


## Picks the focus from the camera (physics state: call in a physics tick).
func update_focus() -> void:
	var space := get_world_3d().direct_space_state
	interactor.update(space, cam.global_position, -cam.global_basis.z)


## Sets the motor's wishes from the intents (see the file comment).
func apply_intents() -> void:
	var move := InputRouter.move_vector()
	motor.move = move
	motor.yaw = cam.yaw
	motor.walk = Input.is_action_pressed(&"walk")
	motor.jump_held = Input.is_action_pressed(&"jump")
	if _pressed(&"jump"):
		motor.press_jump()
	if _pressed(&"crouch"):
		_crouch_latched = not _crouch_latched
	var hold := Input.is_action_pressed(&"crouch_hold")
	var hold_pressed := _pressed(&"crouch_hold")
	if Settings.get_value("controls", "toggle_crouch") == true:
		if hold_pressed:
			_crouch_hold_latched = not _crouch_hold_latched
		hold = _crouch_hold_latched
	motor.crouch = _crouch_latched or hold
	var sprint := Input.is_action_pressed(&"sprint")
	var sprint_pressed := _pressed(&"sprint")
	if Settings.get_value("controls", "toggle_sprint") == true:
		if sprint_pressed:
			_sprint_latched = not _sprint_latched
		if move == Vector2.ZERO:
			_sprint_latched = false
		sprint = _sprint_latched
	motor.sprint = sprint


## Whether `action` went down since the last call for it.
func _pressed(action: StringName) -> bool:
	var down := Input.is_action_pressed(action)
	var edge := down and not bool(_was.get(action, false))
	_was[action] = down
	return edge
