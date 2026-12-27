class_name Player
extends Node3D
## One player (03 §6 "Players"): builds the motor, camera, body, hands,
## stamina, vitals, inventory (its load drives the motor) and the focus
## Interactor (run from the camera each tick) from
## the content's tuning and customization data, and each physics tick
## (before the motor) turns the intents into the motor's
## wishes (18 §3.2): move, view yaw, walk, jump press and hold, crouch and
## sprint. The vitals run on the clock's game minutes each tick, with
## warmth and wetness from the surroundings (climate_at, shelter_at,
## fire_at), the worn garments and the water; standing in a fire's core
## costs health each tick (fire_at's burn rate × delta).
## `crouch` toggles; `crouch_hold` holds, or toggles with the
## controls setting toggle_crouch; `sprint` holds, or toggles with
## toggle_sprint (a toggled sprint ends when the move input stops).
## `reads_input` off: the owner sets the motor's wishes (tests, cutscenes).

## A message for the HUD: a ui.csv key such as "msg.no_room" and the
## values of its placeholders.
signal message(key: String, args: Dictionary)
## Interact on a focused container (open_focused); the game shows its panel.
signal container_opened(container: ItemContainer)
## Interact on a sleep place: {kind, uid, pos, enclosure} (13 §6, §9).
signal sleep_requested(place: Dictionary)
## Interact held on a fire without an igniter (09 §5): the game opens its
## panel.
signal fire_panel_requested(place: FirePlace)
## A drink (12 §6): thirst gained and the chance of stomach illness (Q-165);
## the player's vitals take the thirst.
signal drank(thirst: float, illness_chance: float)
## Something was put down or set up where the ghost stood (confirm_placement).
signal put_down

## Before the motor's own physics tick.
const PHYSICS_PRIORITY := -10

var motor: PlayerMotor
var cam: PlayerCamera
var body: PlayerBody
var breath: BreathPuffs
var hands: PlayerHands
var stamina: PlayerStamina
var vitals := Vitals.new()
## Status effects on the vitals (13 §5) and eating, drinking and healing.
var effects := StatusEffects.new()
var consumer := Consumer.new()
## Lighting rules for igniters in hand (09 §3.2).
var ignition := Ignition.new()
## Interact on a focused fire: quick actions, the lighting hold, the panel.
var fire_use := PlayerFireUse.new(self)
var tools := PlayerTools.new(self)
var trace := MoveTrace.new()
var thermal := Thermal.new()
var interactor: Interactor
var placement := Placement.new()
var inventory := Inventory.new()
## The torch rules and the torch in the left hand (12 §5).
var torch_rules := TorchRules.new()
var offhand := OffhandTorch.new(inventory, torch_rules)
var equipment := Equipment.new()
## The last safe ground position for Unstuck (10 §9).
var safe := SafeGround.new()
## The stack in the right hand and its inventory slot (-1: not from the
## inventory), or null.
var held_stack: ItemStack
var held_slot := -1
var errors: PackedStringArray = []
var reads_input := true
## Where the player last woke from sleep: {kind, uid, pos} (04 §3.2, 13 §6);
## empty until the first sleep.
var respawn := {}
## Deaths since waking at the respawn point within the loop window, and
## the game minute of the last wake (13 §7 death loop, 27 §5).
var wake_deaths := 0
var wake_gmin := 0.0
## Real seconds since the vitals last took damage (13 §6 sleep refusal).
var since_damage_s := 1e9
## Real seconds since the last Unstuck (10 §9 cooldown).
var since_unstuck_s := 1e9

## Sets up the piece a held item stands for (its id); false when it is none,
## then the item itself is placed. The Game sets it to the camp's.
var place_piece: Callable = func(_id: StringName) -> bool: return false
## Secondary went down or up: Callable(bool) -> whether it is for a building.
var work_on_building: Callable = func(_on: bool) -> bool: return false
## Places a new loose item (WorldItem, transform) in the world; the Game
## routes it into its region, by default it joins this node's parent.
var place_item: Callable = func(w: WorldItem, at: Transform3D) -> void:
	get_parent().add_child(w)
	w.global_transform = at
## Game minutes now, for drop times.
var clock_now: Callable = func() -> float: return 0.0
## The climate at an engine position (13 §4), set by the Game: a Dictionary
## with hours, weather_offset_c, height_m, wind_eff_ms and rain_on (rain
## intensity × exposure). Unset: warmth and wetness do not change.
var climate_at := Callable()
## [shelter kind, enclosure 0..1] at an engine position (the Game sets it).
var shelter_at: Callable = func(_pos: Vector3) -> Array: return ["", 0.0]
## What fires give at an engine position with the enclosure there:
## [warmth bonus °C, drying time in game minutes (0: none), burn HP per real
## second] (FireSource.effects_at; none until the game connects the fires).
var fire_at: Callable = func(_pos: Vector3, _enclosure: float) -> Array: return [0.0, 0.0, 0.0]
## True when an engine position is inside a player structure's cells (none
## until structures exist).
var in_structure_at: Callable = func(_pos: Vector3) -> bool: return false

## Sitting and lying on the ground.
var rest := PlayerRest.new()

## The last fire_at answer.
var _fire: Array = [0.0, 0.0, 0.0]
var _crouch_latched := false
var _crouch_hold_latched := false
var _sprint_latched := false
## Intents held at the last apply_intents (press edges).
var _was := {}
## The loose item a reach is going for.
var _taking: WorldItem
## Seconds the drop intent has been held for a throw (-1: not charging).
var _charge_s := -1.0
var _hurts_seen := 0
var _use_left_s := -1.0  # eating or healing with the held item; -1 idle
var _torch_gmin := -1.0  # game minute of the last torch tick; -1 before the first
var _left_shown: ItemStack  # the off-hand stack whose look the left hand shows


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
	add_child(placement)
	var movement := ContentDB.tuning("movement")
	if not motor.setup(movement) or not cam.setup(motor, ContentDB.tuning("camera")):
		errors.append_array(motor.errors + cam.errors)
		return false
	rest.setup(cam, ContentDB.tuning("rest"))
	breath = BreathPuffs.new()
	breath.name = "Breath"
	cam.add_child(breath)
	if not breath.setup(ContentDB.tuning("breath")):
		Log.warn("player", "breath tuning missing: no breath puffs")
	if not ignition.setup(ContentDB.tuning("ignition")):
		Log.warn("player", "ignition tuning missing: nothing lights")
	if not torch_rules.setup(ContentDB.tuning("fire").get("torch", {})):
		Log.warn("player", "torch tuning missing: no torches")
	var ok := body.setup(motor, cam, scene, clips, movement, ContentDB.tuning("body"))
	if not ok:
		errors.append_array(body.errors)
		return false
	return _setup_helpers(look, cust)


## Stamina, vitals, focus, inventory, appearance and hands, after the body
## exists.
func _setup_helpers(look: Dictionary, cust: Dictionary) -> bool:
	var assist := float(Settings.get_value("controls", "aim_assist"))
	var ok := stamina.setup(motor, ContentDB.tuning("stamina"))
	ok = ok and vitals.setup(ContentDB.tuning("vitals"))
	ok = ok and thermal.setup(ContentDB.tuning("thermal"))
	ok = ok and effects.setup(ContentDB.tuning("effects"))
	if ok and not consumer.setup(vitals, effects, ContentDB.tuning("effects")):
		errors.append("effects: missing illness or heal")
		return false
	ok = ok and interactor.setup(ContentDB.tuning("interaction"), OS.has_feature("mobile"), assist)
	ok = ok and inventory.setup(ContentDB.tuning("inventory"))
	if not ok:
		errors.append_array(
			(
				stamina.errors
				+ vitals.errors
				+ thermal.errors
				+ effects.errors
				+ interactor.errors
				+ inventory.errors
			)
		)
		return false
	motor.landed.connect(func(_impact_ms: float, hp: float) -> void: vitals.hurt(hp))
	stamina.drown_damage.connect(vitals.hurt)
	vitals.effects = effects
	ExploreMode.apply(self)
	drank.connect(
		func(thirst: float, illness: float) -> void:
			consumer.drink(thirst, illness, clock_now.call())
	)
	inventory.changed.connect(_on_inventory_changed)
	inventory.changed.connect(_check_held)
	equipment.changed.connect(_apply_bag)
	equipment.changed.connect(_show_worn)
	interactor.exclude = [motor.get_rid()]
	tools.hit.exclude = [motor.get_rid()]
	if not tools.setup(ContentDB.tuning("gathering")):
		Log.warn("player", "gathering tuning: %s: no tool swings" % ", ".join(tools.errors))
	tools.landed.connect(cam.kick.on_swing)
	motor.landed.connect(cam.kick.on_land)
	var chips := HitChips.new()
	add_child(chips)
	if chips.setup(ContentDB.tuning("gathering").get("chips", {})):
		tools.landed.connect(chips.burst)
	placement.exclude = [motor.get_rid()]
	if not safe.setup(ContentDB.tuning("unstuck")):
		Log.warn("player", "unstuck tuning missing: no safe position")
	if not body.configure_feedback(ContentDB.tuning("body_fx")):
		Log.warn("player", "body_fx tuning missing: no body feedback")
	for m: String in body.apply_appearance(look, cust):
		Log.warn("appearance", "missing %s" % m)
	if not _attach_hands():
		return false
	body.rig_changed.connect(_attach_hands)
	body.sway.setup(ContentDB.tuning("hands").get("sway", {}))
	body.swing_motion = tools.motion
	body.hand_view = tools.hand_in_view
	body.support_view = tools.support_in_view
	body.hands_in_use = _hands_in_use
	body.hands_shown.connect(hands.show_sleeves)
	_show_worn()
	return true


## Which hands do something, for the player's own camera: x left, y right.
func _hands_in_use() -> Vector2:
	if (
		motor.state == PlayerMotor.State.MANTLING
		or motor.state == PlayerMotor.State.SWIMMING
		or motor.carry_mode != PlayerMotor.Carry.NONE
	):
		return Vector2.ONE
	var left := hands.held_left != null or body.support_arm.amount > 0.0
	var right := hands.held != null and not hands.held_in_left
	right = right or hands.is_reaching() or tools.swing.busy() or tools.view.pulled > 0.0
	return Vector2(float(left), float(right))


## The worn clothing on the body (11 §4): garment id -> colour variant.
func _show_worn() -> void:
	var worn := {}
	for slot: StringName in Equipment.SLOTS:
		var s: ItemStack = equipment.worn[slot]
		if s != null and s.def.category == &"clothing":
			worn[String(s.def.id)] = s.variant
	body.set_worn(worn)


## The movement rules follow the carried load (12 §5, 10 §4.1): the
## inventory and the worn items over the capacity.
func _on_inventory_changed() -> void:
	motor.load_ratio = 0.0 if vitals.held else load_ratio()


## The bag on the back sets the inventory's size and capacity (12 §5);
## what no longer fits drops at the feet.
func _apply_bag() -> void:
	var bag: ItemStack = equipment.worn[&"back"]
	var e := bag.def.effect if bag != null else {}
	var overflow := inventory.resize(int(e.get("slots_add", 0)), float(e.get("kg_add", 0.0)))
	var cfg := ContentDB.tuning("handling")
	for s in overflow:
		if HandlingRules.missing(cfg).is_empty():
			_drop(_to_world(s), cfg)
		else:  # no drop numbers: set it down at the chest, never lose it
			place_item.call(_to_world(s), Transform3D(Basis(), chest_position()))
	_on_inventory_changed()


func load_ratio() -> float:
	var cap := inventory.capacity_kg
	return (inventory.weight_kg() + equipment.weight_kg()) / cap if cap > 0.0 else 0.0


## Wears the item of inventory slot `i` (12 §5, Q-161); what was worn in
## its slot goes into slot `i`. False when the slot holds nothing wearable.
func equip_slot(i: int) -> bool:
	var s: ItemStack = inventory.slots[i] if i >= 0 and i < inventory.slots.size() else null
	if s == null or Equipment.slot_of(s.def) == &"":
		return false
	inventory.remove(i)
	var old := equipment.equip(s)
	if old != null:
		inventory.slots[i] = old
		inventory.changed.emit()
	return true


## Takes off what is worn in `slot` into the inventory; when it does not
## fit it drops at the feet (Q-161). Returns the drop, or null.
func unequip(slot: StringName) -> WorldItem:
	var s := equipment.unequip(slot)
	if s == null or inventory.take(s, false) == Inventory.Take.STORED:
		return null
	var cfg := ContentDB.tuning("handling")
	if not HandlingRules.missing(cfg).is_empty():
		equipment.equip(s)  # nowhere to put it: it stays worn
		return null
	return _drop(_to_world(s), cfg)


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if placing():
		InputRouter.placing = false


func _on_intent(intent: StringName, kind: StringName) -> void:
	if not reads_input or not UiState.playing():
		return
	if intent == &"interact" and kind == &"tap":
		if (
			not take_focused()
			and not fire_use.tap()
			and not open_focused()
			and not _sleep_focused()
		):
			_drink_from_water()
	elif intent == &"interact" and kind == &"hold":
		if not _pack_focused() and not take_focused() and not fire_use.hold():
			_fill_held()
	elif intent == &"interact" and kind == &"release":
		fire_use.release()
	elif intent == &"drop" and kind == &"tap":
		drop_held()
	elif intent == &"drop" and kind == &"hold" and held_stack != null:
		_charge_s = InputRouter.HOLD_SECONDS
	elif intent == &"drop" and kind == &"release" and _charge_s >= 0.0:
		throw_held(_charge_s)
		_charge_s = -1.0
	elif intent == &"secondary":
		if not work_on_building.call(kind == &"press") and kind == &"press":
			toggle_placement()
	elif intent == &"offhand" and kind == &"press":
		_toggle_offhand()
	elif placing() and intent == &"primary" and kind == &"press":
		if not placement.valid and tools.can_swing() and not placement.done.is_valid():
			cancel_placement()  # aimed at something to strike, not to place on
			tools.press()
		else:
			confirm_placement()
	elif intent == &"primary" and kind == &"press":
		if not _start_use() and not _drink_held() and not fire_use.light_in_hand():
			tools.press()
	elif intent == &"primary" and kind == &"release":
		_use_left_s = -1.0  # let go before the use time: nothing consumed
		tools.release()
	elif placing() and kind == &"press" and intent in [&"rotate_cw", &"rotate_ccw"]:
		placement.rotate_steps(1 if intent == &"rotate_cw" else -1)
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
		message.emit("msg.hands_full", {})
		return
	var s: ItemStack = inventory.slots[n]
	if s == null:
		release_held()
		return
	hold_stack(s, n)


## Takes a torch from the belt into the left hand, or stows it (12 §5).
func _toggle_offhand() -> void:
	var r := offhand.toggle(held_stack, held_slot, float(clock_now.call()))
	if r.begins_with("msg."):
		message.emit(r, {})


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
	var in_left := stack.def.tool != null and tools.view.is_left(stack.def.tool.tool_class)
	if not hands.hold(visual, pose, bool(stack.def.flight.get("sticks", false)), in_left):
		visual.free()
		errors.append_array(hands.errors)
		return false
	held_stack = stack
	held_slot = slot
	offhand.right_hand_changed(held_stack, held_slot)
	return true


## Empties the right hand (the held stack stays where it is).
func release_held() -> void:
	var visual := hands.release() if hands else null
	if visual != null:
		visual.queue_free()
	held_stack = null
	held_slot = -1
	_use_left_s = -1.0  # a use stops with the item
	tools.cancel()
	if motor != null:
		motor.carry_mode = PlayerMotor.Carry.NONE
	if placing():
		cancel_placement()  # nothing left to place


## Sets the held stack down (12 §3 "Drop held"): ahead of the chest with a
## small forward speed, as a player-dropped loose item; a belt item leaves
## its slot. Returns the new loose item or null.
func drop_held() -> WorldItem:
	var cfg := ContentDB.tuning("handling")
	if held_stack == null or not HandlingRules.missing(cfg).is_empty():
		return null
	return _drop(_release_to_world(), cfg)


## Drops the whole stack of inventory slot `i` like a held drop (12 §3,
## the bag's Drop action); the hands empty when it is the held slot. Null
## when the slot is empty or the handling numbers are missing.
func drop_slot(i: int) -> WorldItem:
	var cfg := ContentDB.tuning("handling")
	var bad := i < 0 or i >= inventory.slots.size() or inventory.slots[i] == null
	if bad or not HandlingRules.missing(cfg).is_empty():
		return null
	return _drop(_to_world(inventory.remove(i)), cfg)  # the held slot: _check_held empties the hands


## Places `w` ahead of the chest with the drop speed.
func _drop(w: WorldItem, cfg: Dictionary) -> WorldItem:
	var start := HandlingRules.drop_start(chest_position(), -cam.global_basis.z, cfg)
	place_item.call(w, Transform3D(Basis(Vector3.UP, cam.yaw), start[0]))
	w.linear_velocity = start[1]
	return w


## Throws the held stack after a hold of `hold_s` seconds (12 §3 "Throw").
func throw_held(hold_s: float) -> WorldItem:
	var cfg := ContentDB.tuning("handling")
	if (
		held_stack == null
		or not HandlingRules.missing(cfg).is_empty()
		or tools.arms.throw_it(hold_s)
	):
		return null
	var forward := -cam.global_basis.z
	var start := HandlingRules.drop_start(chest_position(), forward, cfg)
	var w := _release_to_world()
	place_item.call(w, Transform3D(Basis(Vector3.UP, cam.yaw), start[0]))
	var speed := HandlingRules.throw_speed(hold_s, w.mass, cfg)
	w.throw(HandlingRules.throw_direction(forward, cfg) * speed, cfg)
	return w


## The chest bone's position, or a point below the eye without a body.
func chest_position() -> Vector3:
	var skel := body.skeleton if body else null
	var bone := skel.find_bone("Chest") if skel else -1
	if bone < 0:
		return cam.global_position
	return skel.global_transform * skel.get_bone_global_pose(bone).origin


## The held stack as a new player-dropped loose item (not yet placed); the
## hands are emptied and a belt stack leaves its slot.
func _release_to_world() -> WorldItem:
	var s := held_stack
	var slot := held_slot
	release_held()
	if slot >= 0:
		inventory.remove(slot)
	return _to_world(s)


## A loose item for `s`, dropped by the player now.
func _to_world(s: ItemStack) -> WorldItem:
	var w := WorldItem.new()
	w.setup(s)
	w.by_player = true
	w.dropped_gmin = clock_now.call()
	return w


## Whether the placement ghost is shown.
func placing() -> bool:
	return placement.ghost != null


## Secondary (12 §4): enters placement with a held item, or cancels it.
func toggle_placement() -> void:
	if placing():
		cancel_placement()
	elif held_stack != null:
		if held_stack.def.place_piece != &"" and place_piece.call(held_stack.def.place_piece):
			return
		placement.water = motor.water
		placement.start(held_stack.def, ContentDB.tuning("handling"), interactor.reach_m)
		interactor.blocked = true
		interactor.update(get_world_3d().direct_space_state, Vector3.ZERO, Vector3.DOWN)
		InputRouter.placing = true


func cancel_placement() -> void:
	placement.stop()
	interactor.blocked = false
	InputRouter.placing = false


## Primary while placing: a valid pose puts the held stack there as a loose
## item at rest; an invalid one reports its reason. Returns the item or null.
func confirm_placement() -> WorldItem:
	if not placing():
		return null
	if not placement.valid:
		message.emit(placement.reason, {})
		return null
	var at := placement.pose
	var done := placement.done
	cancel_placement()
	if done.is_valid():  # a piece to set up, not the held item
		done.call(at)
		put_down.emit()
		return null
	var w := _release_to_world()
	place_item.call(w, at)
	put_down.emit()
	w.sleeping = true
	return w


## Lets go when the held slot no longer holds the held stack.
func _check_held() -> void:
	if held_slot < 0:
		return
	if held_slot >= inventory.slots.size() or inventory.slots[held_slot] != held_stack:
		release_held()


## Starts taking the focused loose item (12 §3): the hand reaches, and at
## contact the stack goes into the inventory ("Take"; a remainder that does
## not fit goes to empty hands) or, with `into_hands`, into the hands
## ("Take in hands", up to the hold limit). False when nothing takeable is
## focused, a reach is running, the load forbids it or the hands are full.
## The first point of fresh water (not the sea) on the view ray within
## reach, or null (Q-165).
func _fresh_water_ahead() -> Variant:
	if motor == null or interactor == null:
		return null
	return WaterRules.fresh_ahead(motor.water, cam.global_transform, interactor.reach_m)


## Starts eating or healing with the held item (13 §9: hold Primary for
## its use_time_s). False when the held item is not consumable.
func _start_use() -> bool:
	if held_stack == null or not Consumer.can_consume(held_stack, clock_now.call()):
		return false
	_use_left_s = float(held_stack.def.effect.get("use_time_s", 0.0))
	return true


## Consumes one of the held item: from its bag slot, or from the hands.
func _consume_held() -> void:
	var s := held_stack
	if s == null or not consumer.consume(s, clock_now.call()):
		return
	if held_slot >= 0:
		inventory.remove(held_slot, 1)  # an emptied slot releases the hand
		return
	s.n -= 1
	if s.n <= 0:
		release_held()


## Drinks once from the held water container (12 §6). False when nothing
## to drink is held.
func _drink_held() -> bool:
	if held_stack == null:
		return false
	var d := WaterRules.drink(held_stack, ContentDB.tuning("drink"))
	if d.is_empty():
		return false
	inventory.changed.emit()  # the weight changed
	drank.emit(d.thirst, d.illness_chance)
	return true


## Fills the held water container with unboiled water from fresh water
## ahead (12 §6 "Fill"). False when there is none or nothing to fill.
func _fill_held() -> bool:
	if held_stack == null or WaterRules.capacity(held_stack) <= 0.0:
		return false
	if _fresh_water_ahead() == null:
		return false
	WaterRules.fill(held_stack, false)
	inventory.changed.emit()
	return true


## With empty hands, one unboiled drink straight from fresh water ahead.
func _drink_from_water() -> bool:
	var cfg := ContentDB.tuning("drink")
	if held_stack != null or cfg.is_empty() or _fresh_water_ahead() == null:
		return false
	drank.emit(float(cfg.thirst), float(cfg.dirty_illness))
	return true


## Opens the focused object's container (07 §2.5): emits container_opened.
## False when nothing with a container is focused.
func open_focused() -> bool:
	var it := interactor.focused if interactor else null
	if it == null or not it.get_parent().has_method(&"item_container"):
		return false
	container_opened.emit(it.get_parent().call(&"item_container"))
	return true


## Asks to sleep at the focused sleep place; false when none is focused.
func _sleep_focused() -> bool:
	var it := interactor.focused if interactor else null
	if it == null or not it.get_parent().has_method(&"sleep_place"):
		return false
	sleep_requested.emit(it.get_parent().call(&"sleep_place"))
	return true


## Packs up the focused tent, box or the like; false when none is focused.
func _pack_focused() -> bool:
	var it := interactor.focused if interactor else null
	if it == null or not it.get_parent().has_method(&"pack_up"):
		return false
	it.get_parent().call(&"pack_up")
	return true


## Gathers at the focused spot, or reaches for the focused loose item and puts it into
## the inventory, never into the hands (Q-298); false when none is focused or it is too heavy.
func take_focused() -> bool:
	var it := interactor.focused if interactor else null
	if it == null or hands.is_reaching():
		return false
	var place := it.get_parent()
	if place.has_method(&"gather"):  # a resource spot, a carcass or a snare
		var full := it.primary_key != ""  # an empty snare has nothing to take
		if full and hands.reach(place.call(&"middle")):
			hands.reached.connect(Callable(place, &"gather"), CONNECT_ONE_SHOT)
		return full
	if not it.get_parent() is WorldItem:
		return false
	if not motor.can_pick_up():
		message.emit("msg.too_heavy", {})
		return false
	_taking = it.get_parent() as WorldItem
	if not hands.reach(_taking.global_position):
		_taking = null
		return false
	hands.reached.connect(_finish_take, CONNECT_ONE_SHOT)
	return true


func _finish_take() -> void:
	var w := _taking
	_taking = null
	if not is_instance_valid(w) or w.is_queued_for_deletion():
		message.emit("msg.gone", {})
		return
	var before := w.stack.n
	var r := inventory.take(w.stack, true)
	if r != Inventory.Take.NO_ROOM:
		message.emit("msg.gain", {"n": before - w.stack.n, "item": tr(w.stack.def.name_key)})
	if r == Inventory.Take.STORED:
		w.queue_free()
		return
	if r == Inventory.Take.PARTLY:
		w.refresh()  # the rest stays where it lies
	message.emit("msg.no_room", {})


func _attach_hands() -> bool:
	if not hands.setup(body.skeleton, ContentDB.tuning("hands")):
		errors.append_array(hands.errors)
		return false
	hands.arm = body.hold_arm
	return true


## The placement node becomes a child in setup(); a player freed before
## that frees it here.
func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:
		trace.arm()
	if what == NOTIFICATION_PREDELETE and placement.get_parent() == null:
		placement.free()


func _physics_process(delta: float) -> void:
	if _charge_s >= 0.0:
		_charge_s += delta  # throw hold time (the hold intent came at HOLD_SECONDS)
	since_damage_s += delta
	since_unstuck_s += delta
	if vitals.hurts != _hurts_seen:
		_hurts_seen = vitals.hurts
		since_damage_s = 0.0
	if _use_left_s >= 0.0:
		_use_left_s -= delta
		if _use_left_s <= 0.0:
			_use_left_s = -1.0
			_consume_held()
	fire_use.tick(delta)
	if motor != null:
		_feel_fires(delta)
		_tick_vitals()
		_tick_torches()
		tools.arms.tick(delta, _charge_s)
		tools.tick(delta, get_world_3d().direct_space_state)
		_show_offhand()
		_light_torches()
		if hands != null and body.animator != null:
			body.animator.hold_pose = hands.held_pose
		if safe.due(delta):
			_sample_safe()
	if reads_input and motor != null:
		apply_intents()
	if placing():
		var space := get_world_3d().direct_space_state
		placement.update(space, cam.global_position, -cam.global_basis.z)
	elif interactor != null and interactor.reach_m > 0.0:
		update_focus()


## Runs the vitals to the clock's now (13 §2, §3) with the motor's sprint,
## then gives their needs to stamina.
func _tick_vitals() -> void:
	_feed_thermal()
	vitals.sprinting = motor.sprinting
	vitals.run_to(clock_now.call())
	effects.expire(clock_now.call())
	stamina.apply_vitals(vitals.hunger, vitals.thirst, vitals.warmth, vitals.rest)
	if body != null:
		body.show_vitals(vitals)
	if breath != null:
		breath.cold = vitals.climate != null and breath.is_cold(thermal.air_c(vitals.climate))


## Keeps the feet position as the safe position when it qualifies (10 §9);
## physics state: call in a physics tick. True when kept.
func _sample_safe() -> bool:
	var at := motor.global_position
	var space := get_world_3d().direct_space_state
	var up := Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(
		at + up * 0.05, at + up * safe.head_m(), motor.collision_mask, [motor.get_rid()]
	)
	var head_hit := space.intersect_ray(query)
	var ground := func(x: float, z: float) -> float: return _ground_height(space, at, x, z)
	var c := {
		"grounded": motor.is_grounded(),
		"depth_m": motor.depth_m,
		"floor_normal": motor.get_floor_normal() if motor.is_on_floor() else Vector3.ZERO,
		"head_clear": head_hit.is_empty(),
		"outdoors": String((shelter_at.call(at) as Array)[0]) == "",
		"in_structure": bool(in_structure_at.call(at)),
		"steep_near": safe.steep_near(ground, at),
	}
	return safe.consider(at, c)


## Height of whatever collides at x, z seen from head room above `at`: a ray
## down from `at` + head room to as far below; starting inside a solid gives
## the start height, no hit the end height, so walls, pits and drops read as
## steep (Q-190).
func _ground_height(space: PhysicsDirectSpaceState3D, at: Vector3, x: float, z: float) -> float:
	var top := at.y + safe.head_m()
	var bottom := at.y - safe.head_m()
	var q := PhysicsRayQueryParameters3D.create(
		Vector3(x, top, z), Vector3(x, bottom, z), motor.collision_mask, [motor.get_rid()]
	)
	q.hit_from_inside = true
	var hit := space.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else bottom


## Asks fire_at what the fires give here and applies their burn for
## `delta` real seconds (09 §3.5); the warmth and drying go to the thermal
## feed.
func _feel_fires(delta: float) -> void:
	var pos := motor.global_position
	_fire = fire_at.call(pos, float((shelter_at.call(pos) as Array)[1]))
	var burn := float(_fire[2])
	if burn > 0.0:
		vitals.hurt(burn * delta)


## Torches (09 §3.1): the one held (the off hand's, else a lit one in the
## right hand) goes out after being wet long enough (swimming, or the rain
## on the player); a lit torch that burned to its end is used up, in the
## bag or in the hands.
func _tick_torches() -> void:
	var now: float = clock_now.call()
	var dt := now - _torch_gmin if _torch_gmin >= 0.0 else 0.0
	_torch_gmin = now
	var held := offhand.held()
	if held == null and TorchRules.is_lit(held_stack, now) and torch_rules.is_torch(held_stack.def):
		held = held_stack
	if held != null and torch_rules.tick_wet(held, dt, now, motor.is_swimming(), vitals.rain_on):
		message.emit("msg.torch_out", {"item": tr(held.def.name_key)})
	for i in inventory.slots.size():
		var s: ItemStack = inventory.slots[i]
		if _burnt_down(s, now):
			inventory.remove(i)
	if held_slot < 0 and _burnt_down(held_stack, now):
		release_held()


## Follows light `s` as it burns; true when it is used up. A lamp that ran
## out of fuel stays.
func _burnt_down(s: ItemStack, now: float) -> bool:
	if s == null or s.lit_until < 0.0 or not torch_rules.is_torch(s.def):
		return false
	torch_rules.burn_down(s, now)
	if not TorchRules.burnt_out(s, now):
		return false
	message.emit("msg.torch_out", {"item": tr(s.def.name_key)})
	var lamp := torch_rules.fuel_of(s.def) != ""
	if lamp:
		torch_rules.put_out(s, now)
	return not lamp


## Keeps the left hand showing the off-hand torch (its held_pose, mirrored;
## small_1h without an offset for it), or nothing.
func _show_offhand() -> void:
	var s := offhand.held()
	if s == _left_shown or hands == null:
		return
	var old := hands.release_left()
	if old != null:
		old.queue_free()
	_left_shown = null
	if s == null:
		return
	var pose := String(s.def.held_pose)
	if not (ContentDB.tuning("hands").get("held_offsets", {}) as Dictionary).has(pose):
		pose = "small_1h"
	var look := WorldItem.visual_of(s.def)
	_left_shown = s  # shown, or refused once (not retried every frame)
	if not hands.hold_left(look, pose):
		Log.warn("player", "; ".join(hands.errors))
		look.free()


## A held lit torch burns at its head (09 §2, §8), in either hand.
func _light_torches() -> void:
	if hands == null:
		return
	var now: float = clock_now.call()
	_torch_flame(hands.held, held_stack, now)
	_torch_flame(hands.held_left, offhand.held(), now)


func _torch_flame(look: Node3D, s: ItemStack, now: float) -> void:
	if look == null:
		return
	var burns := look.get_node_or_null(^"TorchFlame") as TorchFlame
	var lit := s != null and torch_rules.is_torch(s.def) and TorchRules.is_lit(s, now)
	if lit and burns == null:
		burns = TorchFlame.on(look, torch_rules.numbers(s.def))
	elif not lit and burns != null:
		look.remove_child(burns)
		burns.queue_free()


## Gives the vitals the thermal conditions here (13 §4): climate, worn
## garments, shelter, fire, rain and water. No climate source: none.
func _feed_thermal() -> void:
	if not climate_at.is_valid():
		vitals.climate = null
		return
	var pos := motor.global_position
	var e: Dictionary = climate_at.call(pos)
	var c := vitals.climate if vitals.climate != null else Thermal.Conditions.new()
	c.hours = float(e.hours)
	c.weather_offset_c = float(e.weather_offset_c)
	c.height_m = float(e.height_m)
	c.wind_eff_ms = float(e.wind_eff_ms)
	c.garment_c = equipment.warmth_c()
	var shelter: Array = shelter_at.call(pos)
	c.shelter = String(shelter[0])
	c.enclosure = float(shelter[1])
	c.fire_c = float(_fire[0])
	vitals.dry_mult = thermal.fire_dry_mult(float(_fire[1]))
	vitals.thermal = thermal
	vitals.climate = c
	vitals.rain_on = float(e.rain_on)
	vitals.wet_gain_mult = equipment.wet_gain_mult()
	var feet := equipment.feet_covered()
	vitals.wetness = thermal.wetness_in_water(
		vitals.wetness, motor.is_swimming(), motor.is_wading(), feet
	)


## Picks the focus from the camera (physics state: call in a physics tick).
func update_focus() -> void:
	var space := get_world_3d().direct_space_state
	interactor.update(space, cam.global_position, cam.aim_dir())


## Sets the motor's wishes from the intents (see the file comment).
func apply_intents() -> void:
	var move := InputRouter.move_vector()
	motor.move = move
	motor.yaw = cam.yaw
	motor.walk = Input.is_action_pressed(&"walk")
	motor.jump_held = Input.is_action_pressed(&"jump")
	var jump := _pressed(&"jump")
	var was_resting := rest.resting()
	var can := motor.is_grounded() and not motor.is_swimming() and not motor.is_wading()
	var held := Input.is_action_pressed(&"crouch")
	if rest.update(held, jump or move != Vector2.ZERO, can, get_physics_process_delta_time()):
		_crouch_latched = true
	elif was_resting:
		_crouch_latched = false
	if jump and not was_resting:
		motor.press_jump()
	if _pressed(&"crouch") and not was_resting:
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
	var tick_s := get_physics_process_delta_time()
	trace.tick(tick_s, move != Vector2.ZERO, motor.global_position, MoveTrace.state_of.bind(motor))


## Whether `action` went down since the last call for it.
func _pressed(action: StringName) -> bool:
	var down := Input.is_action_pressed(action)
	var edge := down and not bool(_was.get(action, false))
	_was[action] = down
	return edge
