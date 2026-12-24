extends TestCase
## Fishing (14 §6): bite times, where a line can be cast, and the way of a
## cast: bite, pulling in, too late, let go, walked off.


class FakeWater:
	extends RefCounted
	var kind := &"lake"
	var deep := 2.0
	var surface := 0.0

	func kind_at(_p: Vector3) -> StringName:
		return kind

	func depth_at(_p: Vector3) -> float:
		return deep

	func surface_y(_p: Vector3) -> float:
		return surface


const CFG := {
	"class": "fish",
	"min_m": 3.0,
	"max_m": 8.0,
	"depth_m": 0.5,
	"bite_s": [20.0, 90.0],
	"low_sun_h": [[5.0, 7.0], [19.0, 21.0]],
	"low_sun_mult": 0.6,
	"rain_from": 0.1,
	"rain_mult": 0.8,
	"noon_h": [11.0, 16.0],
	"noon_mult": 1.3,
	"react_s": 1.5,
	"reel_s": 2.0,
	"leave_m": 2.0,
	"cast_s": 1.0,
	"kinds": {"lake": "perch", "river": "trout"},
}

var _root: Node3D
var _water: FakeWater
var _caught: Array[StringName] = []


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_water = FakeWater.new()
	_caught.clear()


func after_each() -> void:
	_root.free()


func test_t_14_8_bite_times() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for c: Array in [[9.0, 0.0, 1.0], [6.0, 0.0, 0.6], [12.0, 0.0, 1.3], [20.0, 1.0, 0.48]]:
		var lo := INF
		var hi := 0.0
		for i in 500:
			var s := FishingRules.bite_in_s(rng, c[0], c[1], CFG)
			lo = minf(lo, s)
			hi = maxf(hi, s)
		var mult := float(c[2])
		check(lo >= 20.0 * mult - 0.01 and hi <= 90.0 * mult + 0.01, "%s: %f to %f" % [c, lo, hi])
		check(lo < 25.0 * mult and hi > 85.0 * mult, "%s uses the whole span" % [c])


func test_where_a_cast_lands() -> void:
	var eye := Vector3(0, 1.6, 0)
	var near := FishingRules.spot(eye, Vector3(0, -1.6, -1), _water, CFG)
	check_near(near.z, -3.0, 0.01, "not nearer than the least")
	var there := FishingRules.spot(eye, Vector3(0, -1.6, -5), _water, CFG)
	check_near(there.z, -5.0, FishingRules.STEP_M + 0.01, "where it is aimed")
	var far := FishingRules.spot(eye, Vector3(0, 0.2, -1), _water, CFG)
	check_near(far.z, -8.0, 0.01, "not farther than the most")
	check_eq(far.y, 0.0, "on the surface")
	check(not FishingRules.spot(eye, Vector3.DOWN, _water, CFG).is_finite(), "straight down")
	check(
		not FishingRules.spot(Vector3(0, 30, 0), Vector3.FORWARD, _water, CFG).is_finite(), "cliff"
	)


func test_only_deep_fresh_water_has_fish() -> void:
	check_eq(FishingRules.fish_at(Vector3.ZERO, _water, CFG), &"perch")
	_water.deep = 0.4
	check_eq(FishingRules.fish_at(Vector3.ZERO, _water, CFG), &"", "too shallow")
	_water.deep = 2.0
	_water.kind = &"sea"
	check_eq(FishingRules.fish_at(Vector3.ZERO, _water, CFG), &"", "none in the sea")


## A player with a rod who has just cast; null without body scenes.
func _fisher() -> Player:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		return null  # content without body scenes (the sample)
	var p := Player.new()
	_root.add_child(p)
	if not check(p.setup(Appearance.default_of(cust), cust), ", ".join(p.errors)):
		return null
	p.motor.process_mode = Node.PROCESS_MODE_DISABLED
	p.process_mode = Node.PROCESS_MODE_DISABLED  # the test steps the rod itself
	p.cam.reads_input = false
	p.motor.water = _water
	await tree.process_frame
	_water.surface = p.cam.global_position.y - 1.6
	var d := ItemDef.new()
	d.id = &"rod"
	d.name_key = "item.rod"
	d.held_pose = "tool_2h"
	d.tool = ItemDef.Tool.new()
	d.tool.tool_class = &"fish"
	d.tool.durability = 3
	p.tools.rod.setup(CFG)
	p.tools.rod.caught.connect(func(f: StringName, _at: Vector3) -> void: _caught.append(f))
	p.hold_stack(ItemStack.of(d), -1)
	check(p.tools.press(), "the rod takes the press")
	check_eq(p.tools.rod.step, PlayerFishing.Step.CAST)
	return p


func _to_bite(rod: PlayerFishing) -> void:
	rod.tick(1.01)
	check_eq(rod.step, PlayerFishing.Step.WAIT)
	rod.tick(rod.bite_s + 0.01)
	check_eq(rod.step, PlayerFishing.Step.BITE)


func test_a_fish_is_pulled_in() -> void:
	var p := await _fisher()
	if p == null:
		return
	var rod := p.tools.rod
	_to_bite(rod)
	rod.press()
	rod.tick(1.9)
	check(_caught.is_empty(), "not yet")
	rod.tick(0.2)
	check_eq(_caught, [&"perch"] as Array[StringName], "one fish")
	check_eq(p.held_stack.dur, 2, "one use of the rod")
	check_eq(rod.step, PlayerFishing.Step.IDLE)


func test_ways_to_lose_it() -> void:
	var p := await _fisher()
	if p == null:
		return
	var rod := p.tools.rod
	_to_bite(rod)
	rod.tick(1.6)
	check_eq(rod.step, PlayerFishing.Step.IDLE, "too late")
	rod.press()
	_to_bite(rod)
	rod.press()
	rod.tick(1.0)
	p.tools.release()
	check_eq(rod.step, PlayerFishing.Step.IDLE, "let go too early")
	rod.press()
	rod.tick(0.5)
	p.motor.global_position.x += 2.5
	rod.tick(0.1)
	check_eq(rod.step, PlayerFishing.Step.IDLE, "walked off")
	rod.press()
	p.release_held()
	check_eq(rod.step, PlayerFishing.Step.IDLE, "put the rod away")
	check(_caught.is_empty(), "nothing caught")
	check(not rod.press(), "no rod, no cast")
