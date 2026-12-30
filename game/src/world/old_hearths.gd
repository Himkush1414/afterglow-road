class_name OldHearths
extends Node3D
## Fire places inside landmarks that someone left cold. One is lit and fed
## like any fire; while it burns, the surfaces of its landmark with the
## material "glow.slot" shine and it hums. The first time, its lines are
## said, a light runs ahead towards the `next` one, and that one is marked on
## the map. The fires and what was woken are saved.
## Data: hearths.json of the content; texts are translation keys.

const FILE := "hearths.json"
const SECTION := "hearths"
## Share of the glow that comes or goes per second, and how it breathes.
const GLOW_PER_S := 0.3
const BREATH := 0.14
const BREATH_HZ := 0.16
## The glow of the smallest fire, and the heat level of the full one.
const LEAST_GLOW := 0.45
const FULL_HEAT := 3.0
## The light that runs ahead: its speed (m/s), way (m), height over the ground,
## and the heat level its sparks look like.
const RUN_MS := 9.0
const RUN_M := 90.0
const RUN_UP_M := 2.4
const RUN_RISE_M := 8.0
const RUN_SPARKS := 4
const RUN_AFTER_S := 2.5

var errors: PackedStringArray = []
## [{item, place, materials, hum, glow, woken}] in the order of the data.
var hearths: Array[Dictionary] = []

var _game: Game
var _t := 0.0


## Adds the hearths of the content to `game`; none without their file.
static func add_to(game: Game) -> void:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return
	var out := OldHearths.new()
	out.name = "OldHearths"
	out._game = game
	game.add_child(out)
	out.setup((doc as Dictionary).hearths)
	if not out.errors.is_empty():
		Log.error("hearths", "; ".join(out.errors))


## The marks of `game`'s hearths for the map; none without them.
static func marks_of(game: Game) -> Array[Dictionary]:
	var all := game.get_node_or_null(^"OldHearths") as OldHearths
	var none: Array[Dictionary] = []
	return all.marks() if all != null else none


func _ready() -> void:
	SaveGame.register_section(SECTION, to_save, load_save)


func _exit_tree() -> void:
	SaveGame.unregister_section(SECTION)


func setup(items: Array) -> void:
	for item: Dictionary in items:
		var land := _game.get_node_or_null("Landmarks/" + String(item.landmark)) as Node3D
		if land == null:
			errors.append("%s: no landmark %s" % [item.id, item.landmark])
			continue
		var at := Vector3(float(item.at[0]), float(item.at[1]), float(item.at[2]))
		var place := _game.add_fire(String(item.fire), land.global_transform.translated_local(at))
		if place == null:
			errors.append("%s: no fire %s" % [item.id, item.fire])
			continue
		place.name_key = String(item.name)
		place.interactable.name_key = place.name_key
		var one := {"item": item, "place": place, "glow": 0.0, "woken": false}
		one.materials = glowing(land, item.glow)
		one.hum = Audio.loop(StringName(String(item.get("hum", ""))), place, true)
		hearths.append(one)


## Gives every surface of `land` with the material `look.slot` its own copy of
## that material, which can shine in `look.colour`; the copies.
static func glowing(land: Node3D, look: Dictionary) -> Array[StandardMaterial3D]:
	var out: Array[StandardMaterial3D] = []
	for m: MeshInstance3D in land.find_children("*", "MeshInstance3D", true, false):
		for k in m.mesh.get_surface_count() if m.mesh != null else 0:
			var own := m.mesh.surface_get_material(k)
			if own == null or own.resource_name != String(look.slot):
				continue
			var shown := m.get_active_material(k) as StandardMaterial3D
			if shown == null:
				continue
			if out.is_empty():
				var copy := shown.duplicate() as StandardMaterial3D
				copy.emission = Color.html(String(look.colour))
				copy.set_meta(&"energy", float(look.energy))
				out.append(copy)
			m.set_surface_override_material(k, out[0])
	return out


## How bright a hearth with a fire of heat level `heat` should be.
static func glow_for(lit: bool, heat: int) -> float:
	return clampf(heat / FULL_HEAT, LEAST_GLOW, 1.0) if lit else 0.0


func _process(delta: float) -> void:
	_t += delta
	for one in hearths:
		var fire := (one.place as FirePlace).fire
		var want := glow_for(fire.is_lit(), fire.heat_level())
		if fire.is_lit() and not one.woken:
			_wake(one)
		if one.glow != want or want > 0.0:
			one.glow = move_toward(one.glow, want, GLOW_PER_S * delta)
			_shine(one)


func _shine(one: Dictionary) -> void:
	var breath := 1.0 + BREATH * sin(_t * TAU * BREATH_HZ)
	for m: StandardMaterial3D in one.materials:
		m.emission_enabled = one.glow > 0.0
		m.emission_energy_multiplier = float(m.get_meta(&"energy")) * one.glow * breath
	if one.hum != null:
		Audio.level(one.hum, one.glow)


func _wake(one: Dictionary) -> void:
	one.woken = true
	var n := hearths.filter(func(o: Dictionary) -> bool: return o.woken).size()
	var to := next_of(one)
	if _game.player != null:
		var key := "msg.hearth_woken" if not to.is_empty() else "msg.hearth_last"
		_game.player.message.emit(key, {"n": n, "of": hearths.size()})
	var memories := _game.get_node_or_null(^"Memories") as Memories
	if memories != null and one.item.has("lines") and not memories.present():
		memories.subtitles.say(one.item.lines)
	if not to.is_empty():
		get_tree().create_timer(RUN_AFTER_S, false).timeout.connect(
			_send.bind(one.place.global_position, to.place.global_position)
		)


## The hearth the light of `one` runs to: its `next`, or the first one after it
## that still sleeps; {} when all are awake.
func next_of(one: Dictionary) -> Dictionary:
	var at := hearths.find_custom(
		func(o: Dictionary) -> bool: return o.item.id == one.item.get("next", "")
	)
	at = maxi(at, 0) if at >= 0 else hearths.find(one)
	for i in hearths.size():
		var o := hearths[(at + i) % hearths.size()]
		if not o.woken:
			return o
	return {}


## Those woken, and those a light ran to: {at (map metres), title, tint}.
func marks() -> Array[Dictionary]:
	var show: Array[Dictionary] = []
	for one in hearths:
		if not one.woken:
			continue
		for o: Dictionary in [one, next_of(one)]:
			if not o.is_empty() and not o in show:
				show.append(o)
	var out: Array[Dictionary] = []
	for o in show:
		var m := _game.world.world_to_map((o.place as FirePlace).global_position)
		var tint := Color.html(String(o.item.glow.colour))
		(
			out
			. append(
				{
					"at": Vector2(m.x, m.z),
					"title": String(o.item.name if o.woken else "hearth.next"),
					"tint": tint if o.woken else tint.lerp(Color.WHITE, 0.6),
				}
			)
		)
	return out


## Lets a light with sparks run over the ground from `from` towards `to`.
func _send(from: Vector3, to: Vector3) -> void:
	var way := to - from
	way.y = 0.0
	var long := minf(way.length(), RUN_M)
	way = way.normalized()
	var node := Node3D.new()
	add_child(node)
	var fx := ContentDB.tuning("fire_fx")
	var phone := Quality.preset_id.begins_with("phone")
	var light := FireLight.new()
	var sparks := FireEmbers.new()
	if not light.setup(fx) or not sparks.setup(fx, phone):
		light.free()
		sparks.free()
		node.queue_free()
		return
	node.add_child(light)
	node.add_child(sparks)
	light.show_level(2)
	sparks.show_level(RUN_SPARKS)
	var go := func(s: float) -> void:
		var at := from + way * s
		var up := _game.world.height_at(at.x, at.z) + RUN_UP_M
		at.y = lerpf(from.y, up, minf(s / RUN_RISE_M, 1.0))
		node.global_position = at
	go.call(0.0)
	var t := create_tween()
	t.tween_method(go, 0.0, long, long / RUN_MS)
	t.tween_callback(func() -> void: sparks.emitting = false)
	t.tween_callback(light.hide)
	t.tween_interval(sparks.lifetime)
	t.tween_callback(node.queue_free)


func to_save() -> Variant:
	var out := {}
	for one in hearths:
		var fire: Dictionary = (one.place as FirePlace).fire.to_save()
		out[String(one.item.id)] = {"woken": one.woken, "fire": fire}
	return out


func load_save(data: Variant) -> bool:
	for one in hearths:
		var d: Dictionary = data.get(String(one.item.id), {}) if data is Dictionary else {}
		one.woken = bool(d.get("woken", false))
		if d.has("fire"):
			(one.place as FirePlace).fire.load_save(d.fire, ContentDB.item)
	return data is Dictionary
