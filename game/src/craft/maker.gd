class_name Maker
extends RefCounted
## Makes things from the book: one press starts it, it takes the recipe's time
## and goes on until the asked number is made or something runs out. Nothing
## is used up before a piece of work is finished. What is set up in the world
## is not made here: its place is to be chosen (`place_wanted`).

## `recipe` was made; `left` found no room in the inventory.
signal made(recipe: RecipeDef, left: Array[ItemStack])
## `recipe` sets up a piece and can be paid: its place is to be chosen.
signal place_wanted(recipe: RecipeDef)

var crafting: Crafting
## The recipe being made, or null, for how long and how many are still to do.
var making: RecipeDef = null
var worked_s := 0.0
var to_do := 0
var item_of: Callable = func(id: StringName) -> ItemDef: return ContentDB.item(id)
var clock_now: Callable = func() -> float: return 0.0
## Whether the player is where `station` can be used.
var near: Callable = func(_station: StringName) -> bool: return true


## Starts to make `r`, `n` times; false when it cannot be made.
func begin(r: RecipeDef, n := 1) -> bool:
	crafting.looked_at(r.id)
	stop()
	if hindrance(r) != "":
		return false
	if r.piece != &"":
		place_wanted.emit(r)
		return true
	making = r
	to_do = n
	return true


func stop() -> void:
	making = null
	worked_s = 0.0
	to_do = 0


## How far the work is, 0 to 1.
func share() -> float:
	return clampf(worked_s / maxf(making.time, 0.01), 0.0, 1.0) if making != null else 0.0


## Works on for `delta` seconds; true when something was finished.
func advance(delta: float) -> bool:
	if making == null:
		return false
	worked_s += delta
	if worked_s < making.time:
		return false
	worked_s = 0.0
	var r := making
	var left: Variant = crafting.make(r, item_of, clock_now.call())
	to_do -= 1
	if left == null or to_do <= 0 or hindrance(r) != "":
		stop()
	if left == null:
		return false
	made.emit(r, left)
	return true


## Why `r` cannot be made here and now: a text key, or "".
func hindrance(r: RecipeDef) -> String:
	if crafting.free and r.time_unit == &"s":
		return ""
	var at_hand: bool = r.station in [&"hand", RecipeDef.BUILDING]
	var first := ""
	if not crafting.known.has(r.id):
		first = "book.no.unknown"
	elif r.time_unit != &"s":
		first = "book.no.fire_work" if r.time_unit == &"gmin" else "book.no.blows"
	elif not crafting.has_tool(r):
		first = "book.no.tool"
	elif crafting.plan(r)[1] != true:
		first = "book.no.parts"
	elif not at_hand and not near.call(r.station):
		first = "book.no.station"
	return first


## What is missing to make `r` once: [{"item": id, "n": how many more}].
func missing(r: RecipeDef) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if crafting.free:
		return out
	for need in needs(r):
		if need.have < need.qty:
			out.append({"item": need.item, "n": need.qty - need.have})
	return out


## [{"item": id, "qty": needed, "have": there are, "options": how many ways}]
## for each thing `r` takes; what is there counts once over all of them.
func needs(r: RecipeDef) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var used := {}
	var plan: Array = crafting.plan(r)[0]
	for i in r.inputs.size():
		var o: Dictionary = plan[i]
		var id := StringName(str(o.item))
		var have := maxi(0, crafting.count_for(r, id) - int(used.get(id, 0)))
		used[id] = int(used.get(id, 0)) + int(o.qty)
		var ways := (r.inputs[i] as Array).size()
		out.append({"item": id, "qty": int(o.qty), "have": have, "options": ways})
	return out
