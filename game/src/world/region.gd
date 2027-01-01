class_name Region
extends Node3D
## One 512 m region of the world (03 §10): holds the region's objects while
## it is loaded. Loading happens in steps the Streamer spreads over frames;
## on load the region applies its saved change set ("delta"), and delta()
## returns what must be saved. A change set names the ground and the object
## file it belongs to: from another world its things are put on today's
## ground and its object numbers are left out. Regions have no content yet (later steps
## add buildings, props, nodes and items as load steps and delta entries).

enum State { UNLOADED, LOADING, ACTIVE, UNLOADING }

## A cliff face leaves its place on the grid by up to this turn (radians),
## these sizes and this depth (m); one with something to mine within CARRY_M
## of its middle stays.
const FACE_TURN := 0.16
const FACE_SCALE := Vector2(1.25, 2.1)
const FACE_DEPTH_M := 0.35
## Share of moss on the ledges of a cliff face.
const CLIFF_MOSS := 0.3
const CARRY_M := 5.0
## Cliff faces are drawn in cells of this size (map metres).
const CELL_M := 64.0
## Physics layers (05 §6): 2 static world, 9 wind blockers.
const CLIFF_LAYERS := (1 << 1) | (1 << 8)

var coord := Vector2i.ZERO
## Loose items of the region (WorldItem children).
var items_root := Node3D.new()
## Scorch mark decals, one per `burnt` entry.
var marks_root := Node3D.new()
## Applied to the saved item entries on load and save (ItemRules via the
## Streamer); identity by default.
var item_filter: Callable = func(entries: Array) -> Array: return entries
## StringName -> ItemDef for loading items.
var item_lookup: Callable = ContentDB.item
var state := State.UNLOADED
## The region file's objects: {kind: {type id: [[sid, x, y, z, yaw, ...], ...]}}
var objects := {}
## Object id -> ItemContainer handed out by container().
var containers := {}
var _delta := {}
## The loaded change set had an item list (so an empty one must be saved).
var _had_items := false
var _steps: Array[Callable] = []
var _world: WorldData
var _kit: RockKit


func _init(region: Vector2i = Vector2i.ZERO) -> void:
	coord = region
	name = "Region_%d_%d" % [region.x, region.y]
	items_root.name = "Items"
	add_child(items_root)
	marks_root.name = "Scorch"
	add_child(marks_root)


## Starts loading with the saved `delta`; the work is done by load_step().
## Without a world (tests) the region has no file content.
func begin_load(delta: Dictionary, world: WorldData = null, kit: RockKit = null) -> void:
	state = State.LOADING
	_delta = delta.duplicate(true)
	_world = world
	_kit = kit
	_steps = [_read_file, _apply_delta, _build_cliffs, _build_rocks]


## Runs the next load step. Returns true when the region is fully loaded.
func load_step() -> bool:
	if not _steps.is_empty():
		var step: Callable = _steps.pop_front()
		step.call()
	if _steps.is_empty():
		state = State.ACTIVE
	return state == State.ACTIVE


## The change set to save for this region (empty while nothing changed);
## "items" holds the loose items still in the region, filtered, and
## "burning" those of them on fire ({id: uid, ends_gmin}).
func delta() -> Dictionary:
	var d := _delta.duplicate(true)
	var entries: Array = []
	for w: Node in items_root.get_children():
		if w is WorldItem and not w.is_queued_for_deletion():
			entries.append((w as WorldItem).to_save(_to_map))
	entries = item_filter.call(entries)
	if not entries.is_empty() or _had_items:
		d["items"] = entries  # an emptied list must still overwrite the old save
	var burning: Array = []
	for w: Node in items_root.get_children():
		var b := (w as WorldItem).burnable if w is WorldItem else null
		if b != null and b.state == Burnable.State.BURNING and not w.is_queued_for_deletion():
			burning.append({"id": (w as WorldItem).uid, "ends_gmin": b.ends_gmin})
	if not burning.is_empty():
		d["burning"] = burning
	var saved: Dictionary = d.get("containers", {})
	for sid: int in containers:
		if (containers[sid] as ItemContainer).opened:
			saved[sid] = (containers[sid] as ItemContainer).to_save()
	if not saved.is_empty():
		d["containers"] = saved
	if _world != null and not d.is_empty():
		d["ground"] = WorldMatch.id(_world, WorldMatch.HEIGHTS)
		d["file"] = WorldMatch.region_id(_world, coord)
	return d


## Makes a change set from another world fit this one: loose things and marks
## go on the ground, the contents of objects with other numbers are dropped.
func _fit_delta() -> void:
	if _world == null or _delta.is_empty():
		return
	if str(_delta.get("ground", "")) != WorldMatch.id(_world, WorldMatch.HEIGHTS):
		for e: Variant in _delta.get("items", []):
			if e is Dictionary and e.get("xform") is Transform3D:
				var xf: Transform3D = e.xform
				xf.origin = _on_ground(xf.origin, WorldMatch.LIFT_M)
				e.xform = xf
		for e: Variant in _delta.get("burnt", []):
			if e is Dictionary and e.get("pos") is Vector3:
				e.pos = _on_ground(e.pos, 0.0)
	if str(_delta.get("file", "")) != WorldMatch.region_id(_world, coord):
		var gone: Dictionary = _delta.get("containers", {})
		if not gone.is_empty():
			Log.warn("region", "%s: %d containers of another world left out" % [name, gone.size()])
		_delta.erase("containers")


## The map position `p` at `lift` metres over the ground.
func _on_ground(p: Vector3, lift: float) -> Vector3:
	var at := _world.map_to_world(p)
	at.y = _world.height_at(at.x, at.z) + lift
	return _world.world_to_map(at)


## The container of object `sid` (07 §2.5 rule 4): restored from this
## region's saved contents when it was opened before (it never rolls
## again), else new and closed. The region saves it once opened.
func container(sid: int, capacity: int, table: StringName = &"") -> ItemContainer:
	if containers.has(sid):
		return containers[sid]
	var c := ItemContainer.new()
	c.setup(sid, capacity, table)
	var saved: Dictionary = _delta.get("containers", {})
	if saved.has(sid):
		c.load_save(saved[sid], item_lookup)
	containers[sid] = c
	return c


## Adds a scorch mark (09 §6) at engine position `at` with radius `r`
## metres to the change set (`burnt`, map coordinates).
func add_scorch(at: Vector3, r: float) -> void:
	var marks: Array = _delta.get("burnt", [])
	marks.append({"pos": _to_map(at), "r": r})
	_delta["burnt"] = marks
	_show_scorch(at, r)


## The scorch marks: [{pos (map coordinates), r}].
func scorches() -> Array:
	return _delta.get("burnt", [])


## A scorch decal of radius `r` at engine position `at`.
func _show_scorch(at: Vector3, r: float) -> void:
	var d := FireGround.scorch_decal(r)
	marks_root.add_child(d)
	if d.is_inside_tree():
		d.global_position = at
	else:
		d.position = at


## Adds a loose item (its global transform is kept).
func add_item(w: WorldItem) -> void:
	_had_items = true
	var xf := w.global_transform if w.is_inside_tree() else w.transform
	if w.get_parent() != null:
		w.get_parent().remove_child(w)
	_know_ground(w)
	items_root.add_child(w)
	w.global_transform = xf


## Loose things that fall through the ground come back to its height.
func _know_ground(w: WorldItem) -> void:
	if _world != null:
		w.ground_at = _world.height_at


func _apply_delta() -> void:
	_fit_delta()
	for e: Variant in item_filter.call(_delta.get("items", [])):
		if not e is Dictionary:
			continue
		var w := WorldItem.from_save(e, item_lookup)
		if w != null:
			_know_ground(w)
			items_root.add_child(w)
			w.global_transform = WorldItem.transform_of(e, _to_node)
	_had_items = _delta.has("items")
	_delta.erase("items")  # live in items_root from now on
	var by_uid := {}
	for w: Node in items_root.get_children():
		if w is WorldItem:
			by_uid[(w as WorldItem).uid] = w
	for e: Variant in _delta.get("burning", []):
		var w: WorldItem = by_uid.get(int(e.get("id", 0))) if e is Dictionary else null
		if w != null and w.burnable != null:
			w.burnable.resume(float(e.get("ends_gmin", 0.0)))
	_delta.erase("burning")  # saved again from the items that still burn
	for e: Variant in _delta.get("burnt", []):
		if e is Dictionary and e.get("pos") is Vector3:
			_show_scorch(_to_node(e.pos), float(e.get("r", 0.0)))


func _to_map(v: Vector3) -> Vector3:
	return _world.world_to_map(v) if _world else v


func _to_node(v: Vector3) -> Vector3:
	return _world.map_to_world(v) if _world else v


func _read_file() -> void:
	objects = {}
	if _world == null:
		return
	var text := (
		_world
		. read_indexed_bytes("regions", "%d_%d.json" % [coord.x, coord.y])
		. get_string_from_utf8()
	)
	if text == "":
		if not _world.errors.is_empty():
			Log.error("region", "; ".join(_world.errors))
			_world.errors.clear()
		return
	var doc: Variant = JSON.parse_string(text)
	if doc is Dictionary:
		objects = (doc as Dictionary).get("objects", {})


## Cliff faces: one MultiMesh per type and CELL_M cell (so the engine can
## cull cells and pick mesh LODs per cell), and one static body holding a
## collision shape per face.
func _build_cliffs() -> void:
	var cliffs: Dictionary = objects.get("cliff", {})
	if cliffs.is_empty() or _kit == null:
		return
	var body := StaticBody3D.new()
	body.name = "Cliffs"
	body.collision_layer = CLIFF_LAYERS
	body.set_meta(Shelter.KIND_META, "rock")
	body.collision_mask = 0
	add_child(body)
	for type_id: String in cliffs:
		var shape := _kit.shape(type_id)
		var cells := {}
		for row: Array in cliffs[type_id]:
			var xf := cliff_transform(_world, row)
			if not _carries(row):
				xf = loosened(xf, row)
			var col := CollisionShape3D.new()
			col.shape = shape
			col.transform = xf
			body.add_child(col)
			var key := Vector2i(floori(float(row[1]) / CELL_M), floori(float(row[3]) / CELL_M))
			if not cells.has(key):
				cells[key] = []
			cells[key].append([xf, RockSet.tone(row)])
		for key: Vector2i in cells:
			var xfs: Array = cells[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = _kit.mesh(type_id)
			mm.instance_count = xfs.size()
			for i in xfs.size():
				mm.set_instance_transform(i, xfs[i][0])
				# no water beside it and its ground far below: the slope is all around it
				var look := Color(CLIFF_MOSS, xfs[i][1], RockSet.NO_WATER_M, RockSet.NO_WATER_M)
				mm.set_instance_custom_data(i, look)
			var draw := MultiMeshInstance3D.new()
			draw.name = "Cliff_%s_%d_%d" % [type_id, key.x, key.y]
			draw.multimesh = mm
			draw.material_override = _kit.crag_material()
			draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			add_child(draw)


func _build_rocks() -> void:
	var rocks: Dictionary = objects.get("rock", {})
	if not rocks.is_empty() and _kit != null:
		RockSet.build(self, _world, _kit, rocks)


## Whether something to mine sits on this cliff face, so that it has to stay.
func _carries(row: Array) -> bool:
	var at := Vector3(float(row[1]), float(row[2]), float(row[3]))
	for rows: Array in (objects.get("node", {}) as Dictionary).values():
		for n: Array in rows:
			if at.distance_to(Vector3(float(n[1]), float(n[2]), float(n[3]))) < CARRY_M:
				return true
	return false


## The place `xf` of a cliff face with a turn, a size and a depth of its own,
## always the same for a row: the faces come in rows on a grid, and all alike
## they would show it. A row can name its size after the pitch; its depth grows
## with it, so that a large face stands no further out of the slope.
static func loosened(xf: Transform3D, row: Array) -> Transform3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(float(row[1]), float(row[3])))
	var normal := xf.basis.z.normalized()
	var half := Vector3(0.0, RockKit.STAND_IN_M.y * 0.5, 0.0)
	var depth := rng.randf_range(-FACE_DEPTH_M, FACE_DEPTH_M)
	var size := rng.randf_range(FACE_SCALE.x, FACE_SCALE.y)
	if row.size() > 6:
		size = float(row[6])
		depth *= size / FACE_SCALE.y
	var centre := xf * half + normal * depth
	var turn := rng.randf_range(-FACE_TURN, FACE_TURN) + (PI if rng.randf() < 0.5 else 0.0)
	var basis := (Basis(normal, turn) * xf.basis).scaled(Vector3.ONE * size)
	return Transform3D(basis, centre - basis * half)


## The nodes drawing this region's cliff faces (one per type and cell).
func cliff_draws() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for n in get_children():
		if n is MultiMeshInstance3D and n.name.begins_with("Cliff"):
			out.append(n)
	return out


## Engine transform of a cliff row [sid, x, y, z, yaw°, pitch°] (map
## coordinates): the face's +Z is the slope's normal, its +Y runs up the
## slope, and the face's centre sits on the row's point, lifted off the
## slope by RockKit.FACE_LIFT_M.
static func cliff_transform(world: WorldData, row: Array) -> Transform3D:
	var yaw := deg_to_rad(float(row[4]))
	var slope := deg_to_rad(float(row[5]))
	var down := Vector3(sin(yaw), 0.0, -cos(yaw))
	var normal := Vector3(down.x * sin(slope), cos(slope), down.z * sin(slope))
	var up := Vector3(-down.x * cos(slope), sin(slope), -down.z * cos(slope))
	var basis := Basis(up.cross(normal), up, normal)
	var centre := world.map_to_world(Vector3(float(row[1]), float(row[2]), float(row[3])))
	return Transform3D(
		basis, centre - up * (RockKit.STAND_IN_M.y * 0.5) + normal * RockKit.FACE_LIFT_M
	)
