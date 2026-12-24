class_name BuildSystem
extends Node3D
## The player's buildings in the world (16 §3, §4, §13): it puts pieces into
## structures and takes them out, draws each kind of piece of a structure
## with one MultiMesh (doors and shutters move: each is a BuildLeaf), gives
## a structure one body to bump into, lets what loses its hold fall in
## waves, and saves it all. A piece of more than one stage is poured: it
## stands wet in its formwork and holds nothing until it has cured (16 §5).

## A structure has got or lost a piece.
signal changed(structure: Structure)
## `piece` was put up at `place`.
signal placed(piece: Structure.Piece, place: Transform3D)
## `piece` has cured at `place`.
signal cured(piece: Structure.Piece, place: Transform3D)
## `piece` fell down at `place`; the owner decides what is left of it.
signal fell(piece: Structure.Piece, place: Transform3D)

const SECTION := "structures"
## Layers: 2 world (stops walkers), 3 player pieces, 9 wind.
const LAYERS := 1 << 1 | 1 << 2 | 1 << 8
const WAVE_S := 0.5
## Game minutes a poured piece takes to cure, and what it stands meanwhile.
const CURE_GMIN := 720.0
const WET_HP := 100.0
## Real seconds between looks at what is still wet.
const LOOK_S := 1.0
const WET_COLOUR := Color(0.25, 0.245, 0.23)
## Plants root no nearer to the middle of a foundation: past its corners
## (1.41 m), so that no fern leans in through a floor or a wall.
const BARE_M := 1.75
## What stands on a floor may lie this much under its top (m).
const STEP_M := 0.5

var structures: Array[Structure] = []
## Structure -> support by key (Support.values).
var support := {}
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0

var _world: WorldData
## Structure -> {"body": StaticBody3D, "draw": {def id: MultiMeshInstance3D},
## "owners": {Piece: shape owner id}, "leaves": {Piece: BuildLeaf}}.
var _shown := {}
## Structures something may fall from -> seconds to the next wave.
var _shaken := {}
var _look_s := 0.0


func setup(world: WorldData) -> void:
	_world = world


func _process(delta: float) -> void:
	for s: Structure in _shaken.keys():
		_shaken[s] -= delta
		if _shaken[s] <= 0.0:
			_fall(s)
	_look_s -= delta
	if _look_s <= 0.0:
		_look_s = LOOK_S
		cure(clock_now.call())


## Ends the wait of every poured piece whose time has come at `now`.
func cure(now: float) -> void:
	for s in structures:
		var ids := {}
		for p in s.all():
			if is_wet(p) and now >= p.ready_gmin:
				p.stage = p.def.stages
				p.hp = p.def.hp
				ids[p.def.id] = true
				cured.emit(p, s.world_place(p.key, p.dir))
		if not ids.is_empty():
			_refresh(s, ids.keys())


static func is_wet(p: Structure.Piece) -> bool:
	return p.stage < p.def.stages


## Puts a piece of `def` where `spot` says; null when the place is taken.
func put(spot: BuildSnap.Spot, def: PieceDef, paid: Array) -> Structure.Piece:
	var s := spot.structure
	if s == null:
		s = Structure.new()
		s.uid = Ids.next()
		s.xform = spot.xform
	var p := s.put(def, spot.key, spot.dir, paid, Ids.next())
	if p == null:
		return null
	if def.stages > 1:
		p.stage = 1
		p.hp = WET_HP
		p.ready_gmin = clock_now.call() + CURE_GMIN
	if not s in structures:
		_show(s)
	_add_shapes(s, p)
	_refresh(s, [def.id])
	placed.emit(p, s.world_place(p.key, p.dir))
	return p


## Takes `p` out of `s`; what rested on it falls after a moment.
func remove(s: Structure, p: Structure.Piece) -> void:
	_drop_piece(s, p)
	_shaken[s] = WAVE_S
	_refresh(s, [p.def.id])


## The structure and piece that `shape` of `body` belongs to, as a ray or a
## sweep reports them; [] when it is no building.
func piece_of(body: Object, shape: int) -> Array:
	for s in structures:
		var shown: Dictionary = _shown[s]
		for p: Structure.Piece in shown.leaves:
			if shown.leaves[p] == body:
				return [s, p]
		if shown.body != body:
			continue
		var owner_id: int = (body as StaticBody3D).shape_find_owner(shape)
		for p: Structure.Piece in shown.owners:
			if shown.owners[p] == owner_id:
				return [s, p]
	return []


## The body of the door or shutter `p` of `s`, or null.
func leaf_of(s: Structure, p: Structure.Piece) -> BuildLeaf:
	return _shown[s].leaves.get(p) as BuildLeaf


## [structure, storey] of the floor `pos` is over, or [] outside.
func room_at(pos: Vector3) -> Array:
	for s in structures:
		var cell := (s.xform.affine_inverse() * (pos + Vector3.UP * STEP_M)) / Structure.CELL
		var c := Vector3i(cell.floor())
		if s.at(Vector4i(c.x, c.z, c.y, Structure.Place.TILE)) != null:
			return [s, c.y]
	return []


## Whether every door and window of this storey is closed by a leaf.
func is_shut(s: Structure, storey: int) -> bool:
	for p in s.all():
		if p.key.z != storey or p.def.slot != &"edge" or p.def.opening == &"":
			continue
		var hangs := p.key
		hangs.w = Structure.Place.HANGS_NORTH
		if p.key.w == Structure.Place.WEST:
			hangs.w = Structure.Place.HANGS_WEST
		var hung := s.at(hangs)
		var leaf := leaf_of(s, hung) if hung != null else null
		if leaf == null or leaf.is_open():
			return false
	return true


## [{"uid", "at": [map x, metres over the ground, map z], "yaw", "pieces"}].
func to_save() -> Array:
	var out := []
	for s in structures:
		var at := s.xform.origin
		var map := _world.world_to_map(at)
		var up := at.y - _world.height_at(at.x, at.z)
		var yaw := s.xform.basis.get_euler().y
		out.append({"uid": s.uid, "at": [map.x, up, map.z], "yaw": yaw, "pieces": s.to_save()})
	return out


## Sets up what was saved in place of what is here; false: no such list.
func load_save(data: Variant) -> bool:
	if data == null:
		return true
	if not data is Array:
		return false
	for s: Structure in structures.duplicate():
		_hide(s)
	for d: Dictionary in data:
		var s := Structure.new()
		s.uid = int(d.uid)
		var at := _world.map_to_world(Vector3(float(d.at[0]), 0.0, float(d.at[2])))
		at.y = _world.height_at(at.x, at.z) + float(d.at[1])
		s.xform = Transform3D(Basis(Vector3.UP, float(d.yaw)), at)
		var lost := s.load_save(d.pieces, ContentDB.piece)
		if not lost.is_empty():
			Log.warn("build", "%d kinds of parts of unknown pieces are lost" % lost.size())
		if s.pieces.is_empty():
			continue
		_show(s)
		var ids := {}
		for p in s.all():
			_add_shapes(s, p)
			ids[p.def.id] = true
		_refresh(s, ids.keys())
	return true


## The bodies of all buildings, for queries that leave them out.
func bodies() -> Array[RID]:
	var out: Array[RID] = []
	for s in structures:
		out.append((_shown[s].body as StaticBody3D).get_rid())
		for leaf: BuildLeaf in _shown[s].leaves.values():
			out.append(leaf.get_rid())
	return out


## Circles (x, z, radius) of the ground the foundations cover.
func holes() -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in structures:
		for p in s.all():
			if p.key.w == Structure.Place.TILE and p.key.z == 0:
				var at := s.world_place(p.key).origin
				out.append(Vector3(at.x, at.z, BARE_M))
	return out


func _show(s: Structure) -> void:
	structures.append(s)
	var body := StaticBody3D.new()
	body.name = "Structure%d" % s.uid
	body.collision_layer = LAYERS
	body.collision_mask = 0
	add_child(body)
	body.global_transform = s.xform
	_shown[s] = {"body": body, "draw": {}, "owners": {}, "leaves": {}}


func _hide(s: Structure) -> void:
	(_shown[s].body as Node).queue_free()
	_shown.erase(s)
	_shaken.erase(s)
	support.erase(s)
	structures.erase(s)


func _add_shapes(s: Structure, p: Structure.Piece) -> void:
	var body: StaticBody3D = _shown[s].body
	if _moves(p.def):
		var leaf := BuildLeaf.new()
		leaf.setup(p, Structure.place(p.key, p.dir), mesh_of(p.def), LAYERS)
		_shown[s].leaves[p] = leaf
		body.add_child(leaf)
		return
	var id := body.create_shape_owner(self)
	_shown[s].owners[p] = id
	var place := Structure.place(p.key, p.dir)
	body.shape_owner_set_transform(id, place)
	var shapes := PieceShapes.of(p.def)
	if shapes.size() == 1:
		body.shape_owner_set_transform(id, place * (shapes[0][1] as Transform3D))
		body.shape_owner_add_shape(id, shapes[0][0])
		return
	# An owner has one transform, so several boxes become one set of points.
	for part: Array in shapes:
		var hull := ConvexPolygonShape3D.new()
		var points := PackedVector3Array()
		var half: Vector3 = (part[0] as BoxShape3D).size * 0.5
		for i in 8:
			var corner := Vector3(half.x if i & 1 else -half.x, half.y if i & 2 else -half.y, 0.0)
			corner.z = half.z if i & 4 else -half.z
			points.append((part[1] as Transform3D) * corner)
		hull.points = points
		body.shape_owner_add_shape(id, hull)


func _drop_piece(s: Structure, p: Structure.Piece) -> void:
	s.remove(p)
	var shown: Dictionary = _shown[s]
	if shown.leaves.has(p):
		(shown.leaves[p] as Node).queue_free()
		shown.leaves.erase(p)
		return
	(shown.body as StaticBody3D).remove_shape_owner(shown.owners[p])
	shown.owners.erase(p)


## Works out what holds `s` now and draws the kinds of pieces in `ids` anew.
func _refresh(s: Structure, ids: Array) -> void:
	support[s] = Support.values(s)
	(_shown[s].body as Node).set_meta(Shelter.KIND_META, _made_of(s))
	for id: StringName in ids:
		_draw(s, id, false)
		_draw(s, id, true)
	changed.emit(s)
	if s.pieces.is_empty():
		_hide(s)


## What most pieces of `s` are made of ("timber", "cement").
static func _made_of(s: Structure) -> String:
	var n := {}
	var most := &""
	for p in s.all():
		n[p.def.category] = int(n.get(p.def.category, 0)) + 1
		if most == &"" or n[p.def.category] > n[most]:
			most = p.def.category
	return String(most)


## Whether a piece opens and shuts.
static func _moves(def: PieceDef) -> bool:
	return def.slot in [&"door", &"window"]


## Draws the pieces `id` of `s`: those still wet, or the others.
func _draw(s: Structure, id: StringName, wet: bool) -> void:
	var places: Array[Transform3D] = []
	var def: PieceDef = null
	for p in s.all():
		if p.def.id == id and is_wet(p) == wet and not _moves(p.def):
			def = p.def
			places.append(Structure.place(p.key, p.dir))
	var draw: Dictionary = _shown[s].draw
	var key := StringName(String(id) + ("_wet" if wet else ""))
	if def == null:
		if draw.has(key):
			(draw[key] as Node).queue_free()
			draw.erase(key)
		return
	if not draw.has(key):
		var node := MultiMeshInstance3D.new()
		node.name = String(key)
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.mesh = wet_mesh_of(def) if wet else mesh_of(def)
		if wet and node.multimesh.mesh == null:  # no formwork: only darker
			node.multimesh.mesh = mesh_of(def)
			var dark := StandardMaterial3D.new()
			dark.albedo_color = WET_COLOUR
			dark.roughness = 0.4
			node.material_override = dark
		(_shown[s].body as Node).add_child(node)
		draw[key] = node
	var many := (draw[key] as MultiMeshInstance3D).multimesh
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])


## The mesh of a piece, or a plain block of its size when it has none.
static func mesh_of(def: PieceDef) -> Mesh:
	var mesh := _mesh_in(def.scene)
	if mesh != null:
		return mesh
	var block := BoxMesh.new()
	block.size = def.size_m
	return block


## The mesh of a poured piece in its formwork (its model with "_wet" in the
## name), or null.
static func wet_mesh_of(def: PieceDef) -> Mesh:
	return _mesh_in(def.scene.trim_suffix("_1.glb") + "_wet_1.glb") if def.scene != "" else null


static func _mesh_in(scene: String) -> Mesh:
	if scene == "" or not ResourceLoader.exists(scene):
		return null
	var look := ItemLook.apply((load(scene) as PackedScene).instantiate() as Node3D)
	var found := ItemLook.meshes(look)
	look.free()
	return null if found.is_empty() else found[0]


## One wave of what nothing holds any more; the next follows in WAVE_S.
func _fall(s: Structure) -> void:
	var waves := Support.falling(s)
	if waves.is_empty():
		_shaken.erase(s)
		return
	_shaken[s] = WAVE_S
	var ids := {}
	for p: Structure.Piece in waves[0]:
		var place := s.world_place(p.key, p.dir)
		_drop_piece(s, p)
		ids[p.def.id] = true
		fell.emit(p, place)
	_refresh(s, ids.keys())
