class_name CampRack
extends StaticBody3D
## A frame the player built to dry things on (15 §4): a tap hangs up what is
## in the hand, a tap with anything else takes down what is dry. Each piece
## dries by itself for the game minutes of its recipe, by the clock, so it
## also dries while the player is away or asleep. It needs no fire.

## The hand is on it.
signal used
## Asked to be taken apart.
signal packed

## Hung pieces are drawn along the frame at this height, metres apart.
const HANG_SHARE := 0.86

var name_key := ""
var room := 6
var size := Vector3.ONE
## [[item id, game minute it was hung up], ...].
var hung: Array = []
var clock_now: Callable = func() -> float: return 0.0
var interactable := Interactable.new()

var _recipes: Array[RecipeDef] = []
var _shown := Node3D.new()


## The recipes of this piece that take game minutes and one kind of thing.
func setup(station: StringName, recipes: Array, places: int, size_m: Vector3) -> void:
	room = places
	size = size_m
	for r: RecipeDef in recipes:
		if r.station == station and r.time_unit == &"gmin" and r.inputs.size() == 1:
			_recipes.append(r)


func _ready() -> void:
	interactable.name_key = name_key
	interactable.primary_key = "prompt.use"
	interactable.hold_key = "prompt.take_apart"
	add_child(interactable)
	add_child(_shown)
	_show()


## Where the hand reaches to (the Player's take action).
func middle() -> Vector3:
	return global_position + global_basis.y * size.y * 0.7


func gather() -> void:
	used.emit()


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()


## What dries `item`, or null.
func recipe_for(item: StringName) -> RecipeDef:
	for r in _recipes:
		for o: Dictionary in r.inputs[0]:
			if StringName(str(o.item)) == item:
				return r
	return null


## Hangs up one `item`; false when it does not dry or there is no room.
func hang(item: StringName) -> bool:
	if hung.size() >= room or recipe_for(item) == null:
		return false
	hung.append([String(item), float(clock_now.call())])
	_show()
	return true


## Takes down what is dry: [{"item", "qty"}].
func take_dry() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var left: Array = []
	var now: float = clock_now.call()
	for h: Array in hung:
		var r := recipe_for(StringName(str(h[0])))
		if r != null and now - float(h[1]) >= r.time:
			out.append({"item": r.output, "qty": r.qty})
		else:
			left.append(h)
	hung = left
	_show()
	return out


## Game minutes until the next piece is dry; -1 when nothing hangs.
func next_gmin() -> float:
	var least := -1.0
	var now: float = clock_now.call()
	for h: Array in hung:
		var r := recipe_for(StringName(str(h[0])))
		if r != null:
			var wait := maxf(r.time - (now - float(h[1])), 0.0)
			least = wait if least < 0.0 else minf(least, wait)
	return least


## Everything on it as it is now, for packing it up.
func contents() -> Array[Dictionary]:
	var out := take_dry()
	for h: Array in hung:
		out.append({"item": h[0], "qty": 1})
	return out


func to_save() -> Array:
	return hung.duplicate(true)


func load_save(data: Array) -> void:
	hung.clear()
	for h: Variant in data:
		if h is Array and (h as Array).size() == 2 and recipe_for(StringName(str(h[0]))) != null:
			hung.append([str(h[0]), float(h[1])])
	_show()


func _show() -> void:
	for c in _shown.get_children():
		c.queue_free()
	for i in hung.size():
		var def := ContentDB.item(StringName(str(hung[i][0])))
		if def == null or not ResourceLoader.exists(def.world_scene):
			continue
		var look := ItemLook.apply((load(def.world_scene) as PackedScene).instantiate() as Node3D)
		var along := (i + 0.5) / room - 0.5
		look.position = Vector3(along * size.x * 0.85, size.y * HANG_SHARE - 0.12, 0.0)
		look.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		_shown.add_child(look)
