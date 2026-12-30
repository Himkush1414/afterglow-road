class_name PlayerFireUse
extends RefCounted
## The player's Interact on a focused fire (09 §5). A tap runs the fire's
## quick action (FireActions.tap) with the held item: used pieces leave the
## bag slot or the hands, a stack handed back goes to the bag (the rest to
## empty hands, else dropped), a message shows. With an igniter in the hand a
## press, short or long, starts to light a cold fire: what the lay lacks comes
## out of the bag (FireLay), or a message says at once what is missing. The
## work then goes on by itself for the igniter's time in the fire's wind, as
## long as the player stays and keeps the igniter in hand; info() is its
## progress. Matches and lighters are also struck in the hand, anywhere (strike):
## what burns then lights what it is held to. At its end
## one attempt (FireActions.light) pays the igniter and
## its stamina. The unlit carry item or an unlit torch takes a flame from a
## burning fire in the same way. A long press with anything else asks for the
## panel (Player.fire_panel_requested), whose Light makes the same attempt.

## The igniter of this id begins to be used at a place (engine position).
signal striking(igniter: String, at: Vector3)

## Farther than this from the fire, the lighting stops.
const LEAVE_M := 3.0
## A flame in the hand reaches what burns this near to where it is held.
const TOUCH_M := 0.25
## The igniter is heard again after this long.
const STRIKE_S := 1.5

var _p: Player

## The lighting under way: {"place": FirePlace, "held": ItemStack, "flame":
## bool, "of_s": seconds in all, "done_s": seconds so far}.
var _lighting := {}
## What the burning match came from: back into the hand when it is out.
var _box: ItemStack


func _init(player: Player) -> void:
	_p = player


## The fire place in focus, or null.
func focused() -> FirePlace:
	var it := _p.interactor.focused if _p.interactor else null
	return it.get_parent() as FirePlace if it != null else null


## True while a fire is being lit or a flame taken.
func lighting() -> bool:
	return not _lighting.is_empty()


## The progress for the bar at the reticle (TargetLife.show_target), {} when
## nothing is being lit.
func info() -> Dictionary:
	if _lighting.is_empty():
		return {}
	var share := float(_lighting.done_s) / maxf(float(_lighting.of_s), 1e-3)
	return {"name_key": "fire.state.igniting", "left": share}


## Keeps the prompt of the fire in focus to what a tap and a hold do now.
func show_prompt() -> void:
	var place := focused()
	if place == null:
		return
	var tap_key := FireActions.tap_prompt(place.fire, _p.held_stack)
	var light := _can_light(place) or _can_flame(place)
	var both := light and tap_key != ""
	if lighting():
		tap_key = "fire.state.igniting"
	elif tap_key == "":
		tap_key = "prompt.light" if light else "prompt.look"
	place.interactable.primary_key = tap_key
	place.interactable.hold_key = "prompt.light" if both else "prompt.look"
	if lighting() or (not both and tap_key in ["prompt.light", "prompt.look"]):
		place.interactable.hold_key = ""


## Interact tapped; false when no fire is focused. When there is nothing to
## do with what is held, the fire's panel is asked for.
func tap() -> bool:
	var place := focused()
	if place == null:
		return false
	var held := _p.held_stack
	if lighting():
		return true
	if FireActions.tap_prompt(place.fire, held) == "":
		return hold()
	var before := held.n if held != null else 0
	var r := FireActions.tap(place.fire, held, _p.clock_now.call(), ContentDB.item)
	if held != null:
		_use_held(held, before - held.n, before)
	if r.give != null:
		_give(r.give)
	if r.key != "":
		_p.message.emit(r.key, {})
	return true


## Interact held (after the hold threshold); false when no fire is focused.
func hold() -> bool:
	var place := focused()
	if place == null:
		return false
	if lighting():
		return true
	if _can_flame(place):
		_start(place, _p.ignition.carry_hold_s(), true)
	elif _can_light(place):
		_begin(place)
	else:
		_p.fire_panel_requested.emit(place)
	return true


## Whether the hand holds what lights `place`, and it is cold.
func _can_light(place: FirePlace) -> bool:
	if place.fire.is_lit():
		return false
	return _p.ignition.igniter_of(_p.held_stack, _p.clock_now.call()) != ""


func _can_flame(place: FirePlace) -> bool:
	return _can_take_flame(_p.held_stack, place.fire, _p.clock_now.call())


## Starts to light `place`, or says what is missing.
func _begin(place: FirePlace) -> void:
	var igniter := _p.ignition.igniter_of(_p.held_stack, _p.clock_now.call())
	if not _ready_to_light(place, igniter):
		return
	var w: Array = place.weather_at.call(place.global_position)
	striking.emit(igniter, place.global_position)
	_start(place, _p.ignition.hold_s(igniter, float(w[1])), false)


## Fills the lay of `place` from the bag for `igniter`; false, with a message,
## when something is still missing. In developer mode it is laid from nothing.
func _ready_to_light(place: FirePlace, igniter: String) -> bool:
	if ExploreMode.on():
		FireLay.give(place.fire)
	var key := FireLay.missing(place.fire, _p.inventory, _p.ignition.bare(igniter))
	if key != "":
		_p.message.emit(key, FireLay.words(key, _p.ignition))
		return false
	FireLay.fill(place.fire, _p.inventory, _p.ignition)
	return true


func _start(place: FirePlace, seconds: float, flame: bool) -> void:
	_lighting = {
		"place": place, "held": _p.held_stack, "flame": flame, "of_s": seconds, "done_s": 0.0
	}


## Counts the lighting on by `delta` real seconds.
func tick(delta: float) -> void:
	show_prompt()
	if _lighting.is_empty():
		return
	var place: Variant = _lighting.place
	if not is_instance_valid(place) or _lighting.held != _p.held_stack:
		_lighting = {}
		return
	if (place as FirePlace).global_position.distance_to(_p.motor.global_position) > LEAVE_M:
		_lighting = {}
		return
	var before := float(_lighting.done_s)
	_lighting.done_s = before + delta
	if float(_lighting.done_s) >= float(_lighting.of_s):
		_finish()
	elif not _lighting.flame and floorf(before / STRIKE_S) < floorf(_lighting.done_s / STRIKE_S):
		var igniter := _p.ignition.igniter_of(_p.held_stack, _p.clock_now.call())
		striking.emit(igniter, (place as FirePlace).global_position)


func _finish() -> void:
	var place: FirePlace = _lighting.place
	var flame := bool(_lighting.flame)
	_lighting = {}
	if flame:
		_take_flame(place)
	else:
		_try(place, _p.held_stack)


## Whether held stack `s` can take a flame from `fire` at `now`: the unlit
## carry item or an unlit torch at a burning fire (09 §3.3).
func _can_take_flame(s: ItemStack, fire: FireSource, now: float) -> bool:
	if _p.ignition.can_take_flame(s, fire, now):
		return true
	return (
		s != null
		and _p.torch_rules.is_torch(s.def)
		and not TorchRules.is_lit(s, now)
		and fire.state == FireSource.State.BURNING
	)


## Lights one unit of the held carry item or torch at `place` if it still
## burns (09 §5).
func _take_flame(place: FirePlace) -> void:
	var held := _p.held_stack
	var now: float = _p.clock_now.call()
	if not _can_take_flame(held, place.fire, now):
		return
	if _p.torch_rules.is_torch(held.def):
		if _fuelled(held):
			_light_one(held, now)
	else:
		_hold_lit(held, _p.ignition.take_flame(held, now))


## Lights one unit of held torch or lamp `held`.
func _light_one(held: ItemStack, now: float) -> void:
	var lit := held if held.n == 1 else held.split(1)
	_p.torch_rules.light(lit, now)
	_hold_lit(held, lit)


## `lit` came from held stack `held`: a single unit is lit in place; one split
## off a stack goes into the hands and the rest stays in its bag slot (or,
## held from the world, goes to the bag).
func _hold_lit(held: ItemStack, lit: ItemStack) -> void:
	if lit == held:
		return
	var from_world := _p.held_slot < 0
	_p.hold_stack(lit, -1)
	if from_world:
		_give(held)


## Primary with something that makes fire in the hands: at a cold fire it
## starts to light it; a flame already there is held to what is looked at;
## matches and a lighter are struck. False when nothing of the kind is held.
func strike() -> bool:
	var held := _p.held_stack
	if held == null:
		return false
	var place := focused()
	if place != null and (_can_light(place) or _can_flame(place)):
		return hold()
	var now: float = _p.clock_now.call()
	if TorchRules.is_lit(held, now) or _p.ignition.igniter_of(held, now) == _p.ignition.flame():
		return touch() or _p.torch_rules.struck(held.def) == str(ItemUse.MATCH)
	var gives := StringName(_p.torch_rules.struck(held.def))
	if gives != &"":
		_make_flame(held, gives, now)
		return true
	if _p.ignition.igniter_of(held, now) == "":
		return false
	_p.message.emit("fire.aim", {})  # sparks need a laid fire
	return true


## Strikes `held`: it burns itself (a lighter), or a burning `gives` out of it
## comes into the hand (a match).
func _make_flame(held: ItemStack, gives: StringName, now: float) -> void:
	striking.emit(str(held.def.id), _p.chest_position())
	if gives == held.def.id and _p.torch_rules.fuel_of(held.def) != "":
		if _fuelled(held):
			_p.torch_rules.light(held, now)
			_p.inventory.changed.emit()
		return
	var before := held.n
	if not ExploreMode.on() and _p.ignition.pay(held, now):
		held.n = 0
	_box = held if held.n > 0 else null
	if held.n < before:
		_use_held(held, before - held.n, before)
	var lit := ItemStack.of(ContentDB.item(gives), 1, now)
	_p.torch_rules.light(lit, now)
	_p.hold_stack(lit, -1)
	_p.inventory.changed.emit()


## After a match in the hand went out: takes the rest of them in hand again.
func take_back() -> void:
	var slot := _p.inventory.slots.find(_box) if _box != null else -1
	_box = null
	if slot >= 0 and slot < _p.inventory.belt_slots:
		_p.hold_stack(_p.inventory.slots[slot], slot)


## Holds the flame in the hand to what is looked at: a light lying there or
## anything that burns catches. False when there is nothing of the kind.
func touch() -> bool:
	var from := _p.cam.global_position
	var ray := PhysicsRayQueryParameters3D.create(
		from, from + _p.cam.aim_dir() * _p.interactor.reach_m
	)
	ray.exclude = _p.interactor.exclude
	var space := _p.get_world_3d().direct_space_state
	var hit := space.intersect_ray(ray)
	var now: float = _p.clock_now.call()
	# a candle is thin: what the hand would reach for counts as well
	var near := _p.interactor.pick(space, from, _p.cam.aim_dir())
	var lamp := (near.get_parent() if near != null else hit.get("collider")) as WorldItem
	if lamp != null and _p.torch_rules.is_torch(lamp.stack.def):
		if _p.torch_rules.light(lamp.stack, now):
			lamp.show_flame()
			return true
	if hit.is_empty():
		return false
	var best: Burnable
	for b: Burnable in _p.get_tree().get_nodes_in_group(Burnable.GROUP):
		if b.distance_to(hit.position) < TOUCH_M:
			if best == null or b.distance_to(hit.position) < best.distance_to(hit.position):
				best = b
	if best == null or _p.vitals.rain_on > float(_p.torch_rules.numbers_wet()):
		return false
	if not best.ignite(now):
		return false
	_p.message.emit("fire.caught", {})
	return true


## Primary with a torch or lamp in the hands: lights it with an igniter from
## the bag that works away from a fire, filling an empty lamp first; a lit lamp
## is put out. False when nothing of the kind is held.
func light_in_hand() -> bool:
	var held := _p.held_stack
	var rules := _p.torch_rules
	if held == null or rules.lit_with().is_empty() or not rules.is_torch(held.def):
		return false
	var now: float = _p.clock_now.call()
	if TorchRules.is_lit(held, now):
		if rules.fuel_of(held.def) == "":
			return false
		rules.put_out(held, now)
		_p.inventory.changed.emit()
		return true
	if strike_for(held, _p.chest_position()):
		_light_one(held, now)
		_p.inventory.changed.emit()
	return true


## Makes a flame for the unlit light `s` at `at`: fills an empty lamp and uses
## an igniter from the bag that works away from a fire. False, with a message,
## when either is missing.
func strike_for(s: ItemStack, at_place: Vector3) -> bool:
	var now: float = _p.clock_now.call()
	var able := _p.torch_rules.lit_with()
	var at := -1
	for i in _p.inventory.slots.size():
		var one: ItemStack = _p.inventory.slots[i]
		if one != null and able.has(str(one.def.id)) and one.dur != 0:
			at = i
			break
	if at < 0 and not ExploreMode.on():
		_p.message.emit("msg.no_flame", {})
		return false
	if not _fuelled(s):
		return false
	if at < 0:
		return true
	var igniter: ItemStack = _p.inventory.slots[at]
	striking.emit(str(igniter.def.id), at_place)
	if not ExploreMode.on() and _p.ignition.pay(igniter, now):
		_p.inventory.remove(at)
	return true


## Whether light `s` has fuel; an empty lamp takes a unit of its fuel from the
## bag, or a message says what it needs.
func _fuelled(s: ItemStack) -> bool:
	var fuel := StringName(_p.torch_rules.fuel_of(s.def))
	if fuel == &"" or s.dur > 0:
		return true
	if ExploreMode.on():
		TorchRules.fill(s)
		return true
	if _p.inventory.take_out(fuel, 1) < 1:
		var def := ContentDB.item(fuel)
		_p.message.emit("msg.no_ammo", {"item": _p.tr(def.name_key) if def != null else ""})
		return false
	TorchRules.fill(s)
	return true


## The panel's Light: one attempt at once, with the igniter in the hand or
## one from the bag.
func attempt(place: FirePlace) -> void:
	var now: float = _p.clock_now.call()
	var with := _p.held_stack
	if _p.ignition.igniter_of(with, now) == "":
		var slot := FireLay.igniter_slot(_p.inventory, _p.ignition, now)
		with = _p.inventory.slots[slot] if slot >= 0 else null
	if with == null and ExploreMode.on():
		with = ItemStack.of(ContentDB.item(StringName(str(_p.ignition.igniter_ids()[0]))))
	if with == null or place.fire.is_lit():
		return
	if not _ready_to_light(place, _p.ignition.igniter_of(with, now)):
		return
	striking.emit(_p.ignition.igniter_of(with, now), place.global_position)
	_try(place, with)


## One lighting attempt on `place` with igniter `with`: it and its stamina are
## paid, the result shown. Nothing happens on a fire that is not laid.
func _try(place: FirePlace, with: ItemStack) -> void:
	var now: float = _p.clock_now.call()
	var igniter := _p.ignition.igniter_of(with, now)
	var w: Array = place.weather_at.call(place.global_position)
	var before := with.n
	var r := FireActions.light(
		place.fire, _p.ignition, with, float(w[1]), float(w[2]), now, place.uid, ExploreMode.on()
	)
	if r.key == "":
		return
	_p.stamina.spend(_p.ignition.stamina(igniter))
	if with == _p.held_stack:
		_use_held(with, before - with.n, before)
	elif with.n <= 0 and with in _p.inventory.slots:
		_p.inventory.remove(_p.inventory.slots.find(with))
	_p.message.emit(r.key, {})


## Takes `used` pieces of `held` (count `before`, now lower by `used`) out
## properly: from its bag slot, or from the hands; an emptied stack leaves
## the hand.
func _use_held(held: ItemStack, used: int, before: int) -> void:
	if used <= 0:
		return
	held.n = before
	var inv := _p.inventory
	var slot := _p.held_slot
	if slot >= 0 and slot < inv.slots.size() and inv.slots[slot] == held:
		inv.remove(slot, used)  # an emptied slot releases the hand
		return
	held.n -= used
	if held.n <= 0:
		_p.release_held()


## Puts `s` in the bag and drops what does not fit ahead.
func _give(s: ItemStack) -> void:
	var n := s.n
	var r := _p.inventory.take(s, true)
	if r != Inventory.Take.NO_ROOM:
		_p.message.emit("msg.gain", {"n": n - s.n, "item": _p.tr(s.def.name_key)})
	if r == Inventory.Take.STORED:
		return
	var w := WorldItem.new()
	w.setup(s)
	w.by_player = true
	w.dropped_gmin = _p.clock_now.call()
	var cfg := ContentDB.tuning("handling")
	var start := HandlingRules.drop_start(_p.chest_position(), -_p.cam.global_basis.z, cfg)
	_p.place_item.call(w, Transform3D(Basis(Vector3.UP, _p.cam.yaw), start[0]))
	w.linear_velocity = start[1]
