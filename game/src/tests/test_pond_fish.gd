extends TestCase
## Pond fish: in the water, near their place, away from the shore, at rest
## when nobody is near.

const CFG := {
	"shoals": [],
	"length_m": [0.6, 1.0],
	"depth_m": [0.2, 0.6],
	"clear_m": 0.5,
	"speed_mps": 0.6,
	"turn_deg_s": 80.0,
	"see_m": 60.0,
	"coats":
	[
		{
			"ground": "#ffffff",
			"patch": "#ff4000",
			"mark": "#101010",
			"patch_share": 0.5,
			"mark_share": 0.2
		}
	],
}

var _world: WorldData
var _water: Water
var _fish: PondFish


func before_each() -> void:
	_world = WorldData.new()
	_water = Water.new()
	_fish = PondFish.new()
	tree.root.add_child(_water)
	tree.root.add_child(_fish)
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	check(_water.setup(_world), ", ".join(_water.errors))


func after_each() -> void:
	_fish.free()
	_water.free()
	_world.free()


## A deep spot of the first lake (map metres).
func _deep_spot() -> Vector2:
	var best := Vector2.ZERO
	var most := 0.0
	var lake: PackedVector2Array = _water.lakes()[0].polygon
	var box := Rect2(lake[0], Vector2.ZERO)
	for p in lake:
		box = box.expand(p)
	for i in 21:
		for j in 21:
			var m := box.position + box.size * Vector2(i, j) / 20.0
			var d := _water.depth_at(_world.map_to_world(Vector3(m.x, 0.0, m.y)))
			if d > most:
				most = d
				best = m
	return best


func _cfg(at: Vector2) -> Dictionary:
	var out := CFG.duplicate(true)
	out.shoals = [{"map": [at.x, at.y], "count": 6, "range_m": 8.0}]
	return out


func test_they_stay_in_the_water_near_their_place() -> void:
	var at := _deep_spot()
	if not check(_fish.setup(_cfg(at), _world, _water), ", ".join(_fish.errors)):
		return
	check_eq(_fish.count(), 6, "six fish")
	var home := _world.map_to_world(Vector3(at.x, 0.0, at.y))
	home.y = _water.surface_y(home)
	var start := _fish.position_of(0)
	var dry := 0
	var far := 0
	for k in 1200:  # a minute
		_fish.swim(0.05, home)
		for i in _fish.count():
			var p := _fish.position_of(i)
			dry += 1 if _water.depth_at(p) < 0.49 or p.y > _water.surface_y(p) else 0
			far += 1 if Vector2(p.x - home.x, p.z - home.z).length() > 14.0 else 0
	check_eq(dry, 0, "never on land or out of the water")
	check_eq(far, 0, "never far from their place")
	check(_fish.position_of(0).distance_to(start) > 0.2, "they move")
	check(_fish.visible, "seen from near by")


func test_at_rest_when_nobody_is_near() -> void:
	var at := _deep_spot()
	check(_fish.setup(_cfg(at), _world, _water), ", ".join(_fish.errors))
	var start := _fish.position_of(0)
	_fish.swim(0.5, _world.map_to_world(Vector3(at.x, 0.0, at.y)) + Vector3(500.0, 0.0, 0.0))
	check(not _fish.visible, "hidden")
	check_eq(_fish.position_of(0), start, "not moved")


func test_a_shoal_on_land_is_an_error() -> void:
	var cfg := _cfg(Vector2(1.0, 1.0))
	cfg.shoals[0].range_m = 0.1
	cfg.clear_m = 500.0
	check(not _fish.setup(cfg, _world, _water), "no water there")
	check(not _fish.setup({}, _world, _water), "no numbers")


func test_the_height_of_the_lake_does_not_hide_them() -> void:
	var at := _deep_spot()
	check(_fish.setup(_cfg(at), _world, _water), ", ".join(_fish.errors))
	var eye := _world.map_to_world(Vector3(at.x, 0.0, at.y))
	eye.y = _water.surface_y(eye) + 2.0
	_fish.swim(0.05, eye)
	check(_fish.visible, "seen from the surface")
	_fish.swim(0.05, eye + Vector3(0.0, 90.0, 0.0))
	check(not _fish.visible, "not from high above")
