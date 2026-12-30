class_name Memories
extends Node3D
## Places that remember: an old writing the player can read (its meaning comes
## as subtitles), and a spirit that rises when the player comes near for the
## first time, speaks, may give an item, and fades. A writing with a picture
## is drawn into the notes of the book when it is read. What was met and
## drawn is saved.
## Data: memories.json of the content; texts are translation keys.

const FILE := "memories.json"
const SECTION := "memories"
const SPIRIT_SHADER := "res://shaders/spirit.gdshader"
const RISE_S := 2.6
const FADE_S := 3.4
const LOOK_S := 0.3
## The light around a spirit, and the motes that rise from it.
const GLOW := Color(0.82, 0.88, 1.0)
const GLOW_M := 5.0
const GLOW_ENERGY := 1.4
const MOTES := 46
const MOTE_M := 0.036
const MOTE_S := 3.4
## Beyond this many times its distance a meeting not yet finished starts anew.
const LEAVE := 3.0

var errors: PackedStringArray = []
var subtitles := Subtitles.new()

var _game: Game
var _items: Array = []
## Ids of the memories whose spirit was met.
var _met := {}
## Ids of the writings whose picture the player has.
var _drawn := {}
var _wait := 0.0
## The one that speaks now: {item, node, material, there, goes}.
var _now := {}


## A writing in the world: tapping it shows what it means.
class Writing:
	extends StaticBody3D
	var read := Callable()

	func middle() -> Vector3:
		return global_position

	## The tap of the player (Player.take_focused).
	func gather() -> void:
		read.call()


## Adds the memories of the content to `game`; none without their file.
static func add_to(game: Game) -> void:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return
	var out := Memories.new()
	out.name = "Memories"
	out._game = game
	game.add_child(out)
	out.setup((doc as Dictionary).memories)
	if not out.errors.is_empty():
		Log.error("memories", "; ".join(out.errors))


func _ready() -> void:
	subtitles.name = "Subtitles"
	var ui := _game.get_node("UI")
	ui.add_child(subtitles)
	ui.move_child(subtitles, 0)
	SaveGame.register_section(SECTION, to_save, load_save)


func _exit_tree() -> void:
	SaveGame.unregister_section(SECTION)


func setup(items: Array) -> void:
	_items = items
	for item: Dictionary in items:
		if item.has("writing"):
			add_child(_writing(item))
		var gift := String((item.get("spirit", {}) as Dictionary).get("gives", ""))
		if gift != "" and ContentDB.item(StringName(gift)) == null:
			errors.append("%s: unknown item %s" % [item.id, gift])


func to_save() -> Variant:
	return {"met": _met.keys(), "drawn": _drawn.keys()}


## Older saves hold only the list of those met.
func load_save(data: Variant) -> bool:
	_met.clear()
	_drawn.clear()
	var all: Dictionary = data if data is Dictionary else {"met": data if data is Array else []}
	for id: Variant in all.get("met", []):
		_met[String(id)] = true
	for id: Variant in all.get("drawn", []):
		_drawn[String(id)] = true
	_show_relics()
	return data is Dictionary or data is Array


## The same for the memories of `game`; none without them.
static func records_of(game: Game) -> Array:
	var m := game.get_node_or_null(^"Memories") as Memories
	return m.records() if m != null else []


## The pictures of the writings in the order of the data (BookPictures).
func records() -> Array:
	var out := []
	for item: Dictionary in _items:
		var r: Dictionary = (item.get("writing", {}) as Dictionary).get("record", {})
		if not r.is_empty():
			out.append(r.merged({"known": _drawn.has(String(item.id))}))
	return out


## The player reads the writing of `item`: its lines come as subtitles, and
## its picture goes into the book.
func read(item: Dictionary) -> void:
	if present():
		return
	subtitles.say(item.writing.lines)
	if not item.writing.has("record") or _drawn.has(String(item.id)):
		return
	_drawn[String(item.id)] = true
	if _game.player != null:
		var all := records()
		var n := all.filter(func(r: Dictionary) -> bool: return r.known).size()
		_game.player.message.emit("msg.drawn", {"n": n, "of": all.size()})


func has_met(id: String) -> bool:
	return _met.has(id)


## Whether a spirit is there now.
func present() -> bool:
	return not _now.is_empty()


func _process(delta: float) -> void:
	if not _now.is_empty():
		_live(delta)
	_wait += delta
	if _wait < LOOK_S or _game.player == null or not _game.player.reads_input:
		return
	_wait = 0.0
	look(_game.player.motor.global_position)


## Lets the spirit near the player at `pos` rise, or go when he is far away.
func look(pos: Vector3) -> void:
	for item: Dictionary in _items:
		if not item.has("spirit"):
			continue
		var far := pos.distance_to(_place(item.spirit.map))
		var near := float(item.spirit.near_m)
		if not _now.is_empty() and _now.item == item and far > near * LEAVE:
			_now.goes = true
		if _now.is_empty() and far <= near and not has_met(String(item.id)):
			_rise(item)


func _place(map: Array) -> Vector3:
	var at := _game.world.map_to_world(Vector3(float(map[0]), 0.0, float(map[1])))
	at.y = _game.world.height_at(at.x, at.z)
	return at


func _writing(item: Dictionary) -> Writing:
	var w: Dictionary = item.writing
	var size: Array = w.size_m
	var body := Writing.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size[0], size[1], size[2])
	shape.shape = box
	body.add_child(shape)
	body.position = _place(w.map) + Vector3.UP * float(size[1]) * 0.5
	body.rotation.y = deg_to_rad(float(w.get("yaw_deg", 0.0)))
	body.read = read.bind(item)
	var focus := Interactable.new()
	focus.name_key = String(w.name)
	focus.primary_key = String(w.action)
	body.add_child(focus)
	return body


func _rise(item: Dictionary) -> void:
	var s: Dictionary = item.spirit
	var node := _figure(s)
	if node == null:
		return
	var material := ShaderMaterial.new()
	material.shader = load(SPIRIT_SHADER)
	for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		m.material_override = material
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := _light()
	node.add_child(light)
	node.add_child(_motes())
	add_child(node)
	node.global_position = _place(s.map)
	material.set_shader_parameter("ground_y", node.global_position.y)
	material.set_shader_parameter("there", 0.0)
	_now = {"item": item, "node": node, "material": material, "there": 0.0, "goes": false}
	_now.light = light
	_turn(1.0)


func _light() -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = GLOW
	light.light_energy = 0.0
	light.omni_range = GLOW_M
	light.position.y = 1.1
	return light


## Small lights that drift up around it.
func _motes() -> CPUParticles3D:
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.disable_fog = true
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.gradient = Gradient.new()
	soft.gradient.set_color(0, Color.WHITE)
	soft.gradient.set_color(1, Color(1, 1, 1, 0))
	look.albedo_texture = soft
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * MOTE_M * 2.0
	quad.material = look
	var fade := Gradient.new()
	fade.set_color(0, Color(GLOW, 0.0))
	fade.set_color(1, Color(1.0, 0.85, 0.9, 0.0))
	fade.add_point(0.3, Color(GLOW, 0.9))
	var out := CPUParticles3D.new()
	out.mesh = quad
	out.amount = MOTES
	out.lifetime = MOTE_S
	out.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	out.emission_box_extents = Vector3(0.45, 0.7, 0.45)
	out.position.y = 0.7
	out.direction = Vector3.UP
	out.spread = 25.0
	out.gravity = Vector3.ZERO
	out.initial_velocity_min = 0.1
	out.initial_velocity_max = 0.35
	out.scale_amount_min = 0.4
	out.color_ramp = fade
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out


## The body the spirit wears: the named parts of a character model at rest.
func _figure(s: Dictionary) -> Node3D:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or not (cust as Dictionary).has("body_scenes"):
		return null
	var path := String(cust.body_scenes[s.body])
	if not ResourceLoader.exists(path):
		return null
	var node: Node3D = (load(path) as PackedScene).instantiate()
	for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		m.visible = s.parts.any(func(p: String) -> bool: return String(m.name).begins_with(p))
	var bones := node.find_children("*", "Skeleton3D", true, false)
	for bone: String in s.get("lost", []):
		var k := (bones[0] as Skeleton3D).find_bone(bone)
		if k >= 0:
			(bones[0] as Skeleton3D).set_bone_pose_scale(k, Vector3.ONE * 0.001)
	if cust.has("clip_library"):
		var clips := AnimationPlayer.new()
		node.add_child(clips)
		clips.add_animation_library("", load(String(cust.clip_library)))
		if clips.has_animation("idle"):
			clips.play("idle")
	return node


func _live(delta: float) -> void:
	var before: float = _now.there
	var step := -delta / FADE_S if _now.goes else delta / RISE_S
	_now.there = clampf(before + step, 0.0, 1.0)
	(_now.material as ShaderMaterial).set_shader_parameter("there", _now.there)
	(_now.light as OmniLight3D).light_energy = GLOW_ENERGY * float(_now.there)
	_turn(delta)
	if before < 1.0 and _now.there >= 1.0:
		var item: Dictionary = _now.item
		subtitles.say(item.spirit.lines, _give.bind(item))
	elif _now.goes and _now.there <= 0.0:
		(_now.node as Node3D).queue_free()
		_now = {}


## The figure faces the player, slowly.
func _turn(delta: float) -> void:
	if _game.player == null:
		return
	var node: Node3D = _now.node
	var to := _game.player.motor.global_position - node.global_position
	var want := atan2(to.x, to.z)
	node.rotation.y = lerp_angle(node.rotation.y, want, minf(delta * 1.5, 1.0))


func _give(item: Dictionary) -> void:
	_met[String(item.id)] = true
	_show_relics()
	if not _now.is_empty():
		_now.goes = true
	var gift := String(item.spirit.get("gives", ""))
	var player := _game.player
	if gift != "" and player != null and ContentDB.item(StringName(gift)) != null:
		GiveCommand.run(player, PackedStringArray([gift]))
		var name_key := ContentDB.item(StringName(gift)).name_key
		player.message.emit("msg.gain", {"n": 1, "item": tr(name_key)})


## What a spirit gave away no longer stands at its place.
func _show_relics() -> void:
	var marks := _game.get_node_or_null(^"Landmarks")
	if marks == null:
		return
	for item: Dictionary in _items:
		var relic := String((item.get("spirit", {}) as Dictionary).get("relic", ""))
		var node := marks.get_node_or_null(NodePath(relic)) if relic != "" else null
		if node != null:
			(node as Node3D).visible = not has_met(String(item.id))
