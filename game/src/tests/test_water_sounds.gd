extends TestCase
## Sounds of water (19 §2.2): where a shore is heard from, that the nearest
## water of a kind counts, and that it fades when there is none.

const CFG := {"by_kind": {"lake": "lake", "stream": "stream"}, "rings_m": [0, 5, 20]}

var _w: WaterSounds
var _ear := Vector3.ZERO


func before_each() -> void:
	_w = WaterSounds.new()
	tree.root.add_child(_w)
	check(_w.setup(CFG))
	_w.ear = func() -> Vector3: return _ear
	# A lake east of x = 4, a stream along z = -20.
	_w.kind_at = func(pos: Vector3) -> StringName:
		if absf(pos.z + 20.0) < 1.0:
			return &"stream"
		return &"lake" if pos.x > 4.0 else &""


func after_each() -> void:
	_w.free()


func _look_around() -> void:
	for i in (CFG.rings_m as Array).size() * WaterSounds.WAYS:
		_w._ask(_ear)


func test_a_shore_is_heard_from_its_middle() -> void:
	_look_around()
	var at: Vector3 = _w._loops[&"lake"].at.position
	check(absf(at.z) < 0.01 and at.x > 4.0, "due east: %s" % at)


func test_the_nearest_of_a_kind_counts() -> void:
	_look_around()
	var lake: Node3D = _w._loops[&"lake"].at
	check(lake.position.length() < 6.0, "from the near ring: %s" % lake.position)
	check_near(_w._loops[&"stream"].at.position.z, -20.0, 0.01)


func test_no_water_no_sound() -> void:
	_look_around()
	check_eq(_w._loops[&"lake"].want, 1.0)
	_ear = Vector3(-500.0, 0.0, 0.0)
	_look_around()
	check_eq(_w._loops[&"lake"].want, 0.0)


func test_every_name_is_an_event() -> void:
	var cfg: Dictionary = ContentDB.tuning("audio").get("water", {})
	for kind: String in cfg.get("by_kind", {}):
		check(Audio.has(StringName(cfg.by_kind[kind])), kind)


func test_the_nearest_fall_is_heard() -> void:
	_w._cfg = CFG.merged({"fall_m": 80.0})
	_w.falls = [Vector3(60, 0, 0), Vector3(0, 0, 30), Vector3(500, 0, 0)]
	check_eq(_w.nearest_fall(Vector3.ZERO), Vector3(0, 0, 30))
	check_eq(_w.nearest_fall(Vector3(460, 0, 0)), Vector3(500, 0, 0))
	check_eq(_w.nearest_fall(Vector3(250, 0, 0)), Vector3.INF, "too far")
