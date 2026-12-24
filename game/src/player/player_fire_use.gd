class_name PlayerFireUse
extends RefCounted
## The player's Interact on a focused fire (09 §5). A tap runs the fire's
## quick action (FireActions.tap) with the held item: used pieces leave the
## bag slot or the hands, a stack handed back goes to the bag (the rest to
## empty hands, else dropped), a message shows. A hold with an igniter on a
## laid fire starts the lighting hold: the igniter's hold time in the fire's
## wind, less the hold already made; letting go cancels; at its end one
## attempt (FireActions.light, attempt()) pays the igniter and its
## stamina. A hold with the unlit carry item or an unlit torch at a
## burning fire takes a flame after carry_hold_s (_take_flame). A hold without either asks for
## the panel (Player.fire_panel_requested), whose Light makes the same
## attempt.

## The igniter of this id begins to be used at a place (engine position).
signal striking(igniter: String, at: Vector3)

var _p: Player
## A lighting hold under way: {"place": FirePlace, "left_s": seconds}.
var _lighting := {}


func _init(player: Player) -> void:
	_p = player


## The fire place in focus, or null.
func focused() -> FirePlace:
	var it := _p.interactor.focused if _p.interactor else null
	return it.get_parent() as FirePlace if it != null else null


## True while a lighting hold runs.
func lighting() -> bool:
	return not _lighting.is_empty()


## Keeps the prompt of the fire in focus to what a tap and a hold do now.
func show_prompt() -> void:
	var place := focused()
	if place == null:
		return
	var held := _p.held_stack
	var now: float = _p.clock_now.call()
	var tap_key := FireActions.tap_prompt(place.fire, held)
	var light := _can_take_flame(held, place.fire, now)
	if place.fire.state == FireSource.State.LAID and _p.ignition.igniter_of(held, now) != "":
		light = true
	var hold_key := "prompt.light" if light else "prompt.look"
	if tap_key == "" and not light:
		hold_key = ""  # the tap shows the panel already
	place.interactable.primary_key = tap_key if tap_key != "" else "prompt.look"
	place.interactable.hold_key = hold_key


## Interact tapped; false when no fire is focused. When there is nothing to
## do with what is held, the fire's panel is asked for.
func tap() -> bool:
	var place := focused()
	if place == null:
		return false
	var held := _p.held_stack
	if FireActions.tap_prompt(place.fire, held) == "":
		_p.fire_panel_requested.emit(place)
		return true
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
	if _can_take_flame(_p.held_stack, place.fire, _p.clock_now.call()):
		_start_hold(place, _p.ignition.carry_hold_s(), true)
		return true
	var igniter := _p.ignition.igniter_of(_p.held_stack, _p.clock_now.call())
	if igniter == "" or place.fire.state != FireSource.State.LAID:
		_p.fire_panel_requested.emit(place)
		return true
	var w: Array = place.weather_at.call(place.global_position)
	striking.emit(igniter, place.global_position)
	_start_hold(place, _p.ignition.hold_s(igniter, float(w[1])), false)
	return true


## Starts a hold of `seconds` (the press already held counts) on `place`:
## lighting it, or with `flame` taking a flame from it.
func _start_hold(place: FirePlace, seconds: float, flame: bool) -> void:
	_lighting = {"place": place, "left_s": seconds - InputRouter.HOLD_SECONDS, "flame": flame}
	if float(_lighting.left_s) <= 0.0:
		_finish()


## Interact let go: a lighting hold ends without an attempt.
func release() -> void:
	_lighting = {}


## Counts the lighting hold down by `delta` real seconds.
func tick(delta: float) -> void:
	show_prompt()
	if _lighting.is_empty():
		return
	_lighting.left_s = float(_lighting.left_s) - delta
	if float(_lighting.left_s) <= 0.0:
		_finish()


func _finish() -> void:
	var place: FirePlace = _lighting.get("place")
	var flame := bool(_lighting.get("flame", false))
	_lighting = {}
	if not is_instance_valid(place):
		return
	if flame:
		_take_flame(place)
	else:
		_try(place)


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
## burns (09 §5): a single unit in place; from a stack one unit is split
## off into the hands and the rest stays in its bag slot (or, held from the
## world, goes to the bag).
func _take_flame(place: FirePlace) -> void:
	var held := _p.held_stack
	var now: float = _p.clock_now.call()
	if not _can_take_flame(held, place.fire, now):
		return
	var from_world := _p.held_slot < 0
	var lit: ItemStack
	if _p.torch_rules.is_torch(held.def):
		lit = held if held.n == 1 else held.split(1)
		_p.torch_rules.light(lit, now)
	else:
		lit = _p.ignition.take_flame(held, now)
	if lit == held:
		return
	_p.hold_stack(lit, -1)
	if from_world:
		_give(held)


## The panel's Light: one attempt at once.
func attempt(place: FirePlace) -> void:
	var igniter := _p.ignition.igniter_of(_p.held_stack, _p.clock_now.call())
	if igniter != "":
		striking.emit(igniter, place.global_position)
	_try(place)


## One lighting attempt on `place` with the held igniter (the end of the
## hold, or the panel): the igniter and its stamina are paid, the
## result shown. Nothing happens without an igniter or on an unlaid fire.
func _try(place: FirePlace) -> void:
	var held := _p.held_stack
	if held == null:
		return
	var now: float = _p.clock_now.call()
	var igniter := _p.ignition.igniter_of(held, now)
	var w: Array = place.weather_at.call(place.global_position)
	var before := held.n
	var r := FireActions.light(
		place.fire, _p.ignition, held, float(w[1]), float(w[2]), now, place.uid
	)
	if igniter != "" and r.key != "":
		_p.stamina.spend(_p.ignition.stamina(igniter))
	_use_held(held, before - held.n, before)
	if r.key != "":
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
