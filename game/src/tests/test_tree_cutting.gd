extends TestCase
## TreeCutting on the sample world (06 §A5.2–3): tree records by id, chops
## adding up to a fall announced once, and the fall turned toward the wind.

const TIERS := [40.0, 120.0, 450.0, 2400.0]
## Map position of the first sample tree.
const TREE := Vector2(20.0, 30.0)
const CFG := {"limb_hits_per_log": 2, "fall_wind_deg": 20, "fall_wind_ref_ms": 20}

var _world: WorldData
var _field: TreeField
var _cut: TreeCutting
var _wind := Vector3.ZERO
var _felled: Array = []


func before_each() -> void:
	_world = WorldData.new()
	_field = TreeField.new()
	tree.root.add_child(_field)
	_cut = TreeCutting.new()
	tree.root.add_child(_cut)
	_wind = Vector3.ZERO
	_felled.clear()


func after_each() -> void:
	_cut.free()
	_field.free()
	_world.free()


func _setup() -> bool:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors)):
		return false
	var defs: Array = (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)
	if not check(_field.setup(_world, defs, {}, TIERS, ContentDB.SAMPLE_ROOT), "field"):
		return false
	var wind := func(_at: Vector3) -> Vector3: return _wind
	var now := func() -> float: return 100.0
	if not check(_cut.setup(_field, _world, defs, wind, now, CFG), ", ".join(_cut.errors)):
		return false
	_cut.tree_felled.connect(func(id: int, yaw: float) -> void: _felled.append([id, yaw]))
	return true


func _first_id() -> int:
	return WorldData.tree_chunk_index(Vector2i(0, 0)) << TreeField.RECORD_BITS


## Engine position at map (x, z), 1.6 m up.
func _eye(map: Vector2) -> Vector3:
	return _world.map_to_world(Vector3(map.x, 1.6, map.y))


func test_a_tree_record_by_id() -> void:
	if not _setup():
		return
	var r := _cut.record_of(_first_id())
	var def: TreeDef = r.get("def")
	check(def != null and def.id == &"small_tree" and def.hp == 60, "its def")
	check((r.get("map", Vector2.INF) as Vector2).distance_to(TREE) < 0.01, "map position")
	check(_cut.record_of(_first_id() + 4000).is_empty(), "no such record")
	check(_cut.record_of(-1).is_empty(), "negative id")


func test_chops_add_up_to_one_fall() -> void:
	if not _setup():
		return
	var id := _first_id()
	var from := _eye(TREE - Vector2(2.0, 0.0))  # west of the tree
	for i in 5:
		_cut.chop(id, 10.0, from)
	check(_felled.is_empty(), "50 of 60")
	_cut.chop(id, 10.0, from)
	check_eq(_felled.size(), 1, "felled by the sixth")
	check_near(
		float(_felled[0][1]) if _felled.size() == 1 else 9.0, 0.0, 1e-3, "away from the hitter"
	)
	check_eq(_cut.felling.state(id), TreeFelling.FALLING)
	_cut.chop(id, 10.0, from)
	check_eq(_felled.size(), 1, "no second fall")
	_cut.chop(_first_id() + 4000, 10.0, from)
	check_eq(_felled.size(), 1, "an unknown tree does nothing")


func test_the_fall_turns_toward_the_wind_at_the_tree() -> void:
	if not _setup():
		return
	_wind = Vector3(0.0, 0.0, 10.0)  # blowing toward +z at 10 m/s
	_cut.chop(_first_id(), 100.0, _eye(TREE - Vector2(2.0, 0.0)))
	check_eq(_felled.size(), 1, "felled")
	if _felled.size() == 1:
		check_near(rad_to_deg(float(_felled[0][1])), 10.0, 1e-2, "10 degrees toward +z")
