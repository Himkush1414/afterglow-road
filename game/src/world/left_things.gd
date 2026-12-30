class_name LeftThings
extends Node3D
## Bags and boxes that someone left at landmarks: containers with a loot table
## that are rolled at the first opening and then keep what is in them, also in
## the save. Data: left_things.json of the content; each stands `at` metres
## from the middle of its `landmark` and looks like the item `look`.

const FILE := "left_things.json"
const SECTION := "left_things"
## The least size a finger or a glance can find (m).
const LEAST_M := 0.3

var errors: PackedStringArray = []

var _game: Game
var _boxes := {}  # id -> ContainerObject


## Adds the things of the content to `game`; none without their file.
static func add_to(game: Game) -> void:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return
	var out := LeftThings.new()
	out.name = "LeftThings"
	out._game = game
	game.add_child(out)
	out.setup((doc as Dictionary).things)
	if not out.errors.is_empty():
		Log.error("left_things", "; ".join(out.errors))


func _ready() -> void:
	SaveGame.register_section(SECTION, to_save, load_save)


func _exit_tree() -> void:
	SaveGame.unregister_section(SECTION)


func setup(things: Array) -> void:
	for thing: Dictionary in things:
		var land := _game.get_node_or_null("Landmarks/" + String(thing.landmark)) as Node3D
		var look := ContentDB.item(StringName(String(thing.look)))
		if land == null or look == null:
			errors.append("%s: no landmark or look" % thing.id)
			continue
		var at := Vector3(float(thing.at[0]), float(thing.at[1]), float(thing.at[2]))
		var box := make(thing, look)
		add_child(box)
		var turn := Basis(Vector3.UP, deg_to_rad(float(thing.get("yaw_deg", 0.0))))
		box.global_transform = land.global_transform * Transform3D(turn, at)
		_boxes[String(thing.id)] = box


## The container of `thing` with the model of the item `look`.
static func make(thing: Dictionary, look: ItemDef) -> ContainerObject:
	var box := ContainerObject.new()
	# always the same number for the same thing, so it rolls the same
	box.sid = String(thing.id).hash()
	box.capacity = int(thing.capacity)
	box.table = StringName(String(thing.table))
	box.name_key = String(thing.name)
	var shown := WorldItem.visual_of(look)
	box.add_child(shown)
	var size := WorldItem.bounds_of(shown)
	var shape := CollisionShape3D.new()
	var body := BoxShape3D.new()
	body.size = size.size.max(Vector3.ONE * LEAST_M)
	shape.shape = body
	shape.position = Vector3(size.get_center().x, body.size.y * 0.5, size.get_center().z)
	box.add_child(shape)
	return box


## The contents of those that were opened.
func to_save() -> Variant:
	var out := {}
	for id: String in _boxes:
		var held := (_boxes[id] as ContainerObject).item_container()
		if held.opened:
			out[id] = held.to_save()
	return out


func load_save(data: Variant) -> bool:
	for id: String in _boxes:
		var box := _boxes[id] as ContainerObject
		box.forget()
		if data is Dictionary and data.get(id) is Array:
			box.item_container().load_save(data[id], ContentDB.item)
	return data is Dictionary
