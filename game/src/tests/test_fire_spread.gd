extends TestCase
## Fire spread (09 §6) with made-up numbers: reach by heat level, the
## ring limit and the wind above it, exposure to ignition by the nearest
## point, reset outside the reach, rain at the object, things that never
## burn, the cap on burning objects per region, and burning objects as
## sources until they burn out, and wind-blown sparks.

const SRC := preload("res://src/tests/test_fire_source.gd")
const BURN := preload("res://src/tests/test_burnable.gd")
const RADII := [0.0, 0.0, 0.8, 1.2, 1.8]

var _root: Node3D
var _spread: FireSpread
var _items := {}
var _weather := [Vector3.ZERO, 0.0, 0.0]
var _now := 0.0


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_spread = FireSpread.new()
	_root.add_child(_spread)
	_spread.set_process(false)  # stepped by the tests
	_weather = [Vector3.ZERO, 0.0, 0.0]
	_spread.weather_at = func(_pos: Vector3) -> Array: return _weather
	_now = 0.0
	_spread.clock_now = func() -> float: return _now
	check(_spread.setup(_cfg()), ", ".join(_spread.errors))


func after_each() -> void:
	_root.free()


func _cfg() -> Dictionary:
	var cfg := SRC.CFG.duplicate(true)
	cfg.types.ringed = cfg.types.pit.duplicate()
	cfg.types.ringed.ring_m = 0.6
	cfg.spread_radius_m = RADII
	cfg.ring_wind_ms = 8.0
	cfg.spread_region_cap = 3
	cfg.types.shut = cfg.types.pit.duplicate()
	cfg.types.shut.enclosed = true
	cfg.spark_level = 3
	cfg.spark_wind_ms = 8.0
	cfg.spark_wind_span_ms = 12.0
	cfg.spark_every_gmin = 30.0
	cfg.spark_chance = 1.0  # so 20 m/s always sparks
	cfg.spark_range_m = 6.0
	cfg.spark_cone_deg = 30.0
	return cfg


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


## A burning fire of type `kind` at heat level 3 at the origin.
func _fire(kind: String) -> FireSource:
	var f := FireSource.new()
	check(f.setup(_cfg(), kind), ", ".join(f.errors))
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	for i in 3:
		f.add(_item("log", 20.0, "F"))
	f.ignite(0.0)
	f.advance_to(2.0)
	_root.add_child(f)
	check_eq(f.heat_level(), 3, "a level-3 fire")
	return f


## A plank 2 m long along x whose near end is `gap` m from the origin.
func _plank(gap: float, flammable := true) -> Burnable:
	var m := MaterialDef.new()
	m.id = &"timber" if flammable else &"cement"
	m.flammable = flammable
	m.ignite_s = 8.0 if flammable else 0.0
	m.burn_gmin_per_kg = 30.0
	var b := Burnable.new()
	b.size = Vector3(2.0, 0.1, 0.3)
	check(b.setup(m, 3.0, BURN.CFG), ", ".join(b.errors))
	_root.add_child(b)
	b.position = Vector3(gap + 1.0, 0.0, 0.0)
	return b


## `n` planks 0.5 m from the origin, pointing away from it, none on the
## x = 0 line.
func _ring_of_planks(n: int) -> Array:
	var out := []
	for i in n:
		var a := (i + 0.5) * TAU / n
		var b := _plank(0.5)
		b.position = Vector3(cos(a), 0.0, sin(a)) * 1.5
		b.rotation.y = -a
		out.append(b)
	return out


func _count(things: Array, state: Burnable.State) -> int:
	return things.filter(func(b: Burnable) -> bool: return b.state == state).size()


## Steps the spread for `seconds` in 0.5 s steps.
func _run(seconds: float, fires: Array, things: Array) -> void:
	for i in roundi(seconds / 0.5):
		_spread.step(0.5, fires, things)


func test_setup_needs_its_keys() -> void:
	var s := FireSpread.new()
	_root.add_child(s)
	check(not s.setup({}), "empty tuning")
	check_eq(s.errors.size(), FireSpread.KEYS.size(), "every key named")


func test_reach_by_level_and_the_ring() -> void:
	check_eq(_spread.radius_m("pit", 1, 0.0), 0.0, "level 1 does not spread")
	check_eq(_spread.radius_m("pit", 3, 0.0), 1.2, "level 3")
	check_eq(_spread.radius_m("pit", 9, 0.0), 1.8, "above the table: its last entry")
	check_eq(_spread.radius_m("ringed", 3, 0.0), 0.6, "the ring limits it")
	check_eq(_spread.radius_m("ringed", 3, 8.0), 0.6, "up to the wind threshold")
	check_eq(_spread.radius_m("ringed", 3, 8.5), 1.2, "a stronger wind carries over the ring")
	check_eq(_spread.radius_m("ringed", 2, 0.0), 0.6, "the ring only limits")


func test_a_plank_inside_the_ring_ignites_after_its_time() -> void:
	var fire := _fire("ringed")
	var near := _plank(0.5)
	var far := _plank(0.7)
	far.position = Vector3(-(0.7 + 1.0), 0.0, 0.0)  # the other side, out of near's reach
	_run(7.5, [fire], [near, far])
	check_eq(near.state, Burnable.State.IDLE, "not yet at 7.5 s")
	_run(0.5, [fire], [near, far])
	check_eq(near.state, Burnable.State.BURNING, "lit at 8 s")
	_run(60.0, [fire], [near, far])
	check_eq(far.state, Burnable.State.IDLE, "0.7 m from a ringed fire: never")
	check_eq(far.exposure_s, 0.0, "and gathers nothing")


func test_a_wall_never_ignites() -> void:
	var fire := _fire("pit")
	var wall := _plank(0.1, false)
	_run(60.0, [fire], [wall])
	check_eq(wall.state, Burnable.State.IDLE, "not flammable")


func test_leaving_the_reach_resets_the_exposure() -> void:
	var fire := _fire("pit")
	var plank := _plank(1.0)
	_run(6.0, [fire], [plank])
	check_near(plank.exposure_s, 6.0, 1e-6, "gathered inside the reach")
	plank.position.x += 1.0
	_run(0.5, [fire], [plank])
	check_eq(plank.exposure_s, 0.0, "outside: back to 0")
	plank.position.x -= 1.0
	_run(6.0, [fire], [plank])
	check_eq(plank.state, Burnable.State.IDLE, "6 s again is not enough")


func test_rain_at_the_object_slows_it() -> void:
	var fire := _fire("pit")
	var plank := _plank(0.5)
	_weather = [Vector3.ZERO, 0.0, 0.5]
	_run(15.5, [fire], [plank])
	check_eq(plank.state, Burnable.State.IDLE, "rain load 0.5: not at 15.5 s")
	_run(0.5, [fire], [plank])
	check_eq(plank.state, Burnable.State.BURNING, "lit at 16 s")


func test_the_region_cap_holds_and_a_freed_slot_is_taken() -> void:
	var fire := _fire("pit")
	var planks := _ring_of_planks(8)
	_run(8.0, [fire], planks)
	check_eq(_count(planks, Burnable.State.BURNING), 3, "the cap: 3 burn")
	_run(30.0, [fire], planks)
	check_eq(_count(planks, Burnable.State.BURNING), 3, "the rest wait")
	var lit: Array = planks.filter(
		func(b: Burnable) -> bool: return b.state == Burnable.State.BURNING
	)
	(lit[0] as Burnable).advance_to(1.0e6)
	check_eq(_count(planks, Burnable.State.BURNT), 1, "one burnt out")
	_run(0.5, [fire], planks)
	check_eq(_count(planks, Burnable.State.BURNING), 3, "a waiting one takes its slot at once")


func test_each_region_has_its_own_cap() -> void:
	_spread.region_of = func(pos: Vector3) -> Vector2i: return Vector2i(0 if pos.x >= 0.0 else 1, 0)
	var fire := _fire("pit")
	var planks := _ring_of_planks(8)
	_run(8.0, [fire], planks)
	var east := planks.filter(func(b: Burnable) -> bool: return b.position.x > 0.0)
	var west := planks.filter(func(b: Burnable) -> bool: return b.position.x < 0.0)
	check_eq(_count(east, Burnable.State.BURNING), 3, "3 in one region")
	check_eq(_count(west, Burnable.State.BURNING), 3, "and 3 in the other")


## A plank like _plank(0.5), side by side with `other` with a gap of `gap`
## m between their long sides.
func _beside(other: Burnable, gap: float) -> Burnable:
	var b := _plank(0.5)
	b.position = other.position + Vector3(0.0, 0.0, other.size.z + gap)
	return b


func test_a_burning_object_lights_its_neighbours_within_its_reach() -> void:
	var lit := _plank(0.5)
	check(lit.ignite(0.0), "lit by hand")
	check_eq(lit.heat_level(), 2, "a light object burns at level 2")
	var near := _beside(lit, 0.5)  # centres 0.8 m apart: box to box counts
	var far := _beside(near, 0.0)  # 0.8 m from the lit one's side
	var ahead := _plank(0.5)  # end to end: 0.5 m from its end, 1.5 m from its centre
	ahead.position = lit.position + Vector3(lit.size.x + 0.5, 0.0, 0.0)
	_run(8.0, [], [lit, near, far, ahead])
	check_eq(near.state, Burnable.State.BURNING, "0.5 m away: lit at 8 s")
	check_eq(ahead.state, Burnable.State.BURNING, "from the nearest point, not the centre")
	check_eq(far.state, Burnable.State.IDLE, "0.8 m away: not yet")


func test_a_burnt_object_no_longer_spreads() -> void:
	var lit := _plank(0.5)
	lit.ignite(0.0)  # burns 3 kg x 30 = 90 game minutes
	var near := _beside(lit, 0.5)
	_now = 90.0
	_run(0.5, [], [lit, near])
	check_eq(lit.state, Burnable.State.BURNT, "moved on to burnt by the spread")
	_run(60.0, [], [lit, near])
	check_eq(near.state, Burnable.State.IDLE, "nothing reaches it from a burnt one")


func test_a_burnt_object_reports_its_scorch_mark_once() -> void:
	var marks: Array = []
	_spread.scorched.connect(func(at: Vector3, r: float) -> void: marks.append([at, r]))
	var lit := _plank(0.5)  # at (1.5, 0, 0)
	lit.size = Vector3(0.3, 0.5, 1.6)  # longest side across
	lit.ignite(0.0)  # burns 90 game minutes
	lit.burnt.connect(func(_c: int) -> void: _root.remove_child(lit))  # as a loose item does
	_now = 89.0
	_run(0.5, [], [lit])
	check(marks.is_empty(), "nothing while it burns")
	_now = 90.0
	_run(0.5, [], [lit])
	check_eq(marks.size(), 1, "one mark when it burns away")
	if marks.size() == 1:
		check(
			(marks[0][0] as Vector3).is_equal_approx(Vector3(1.5, -0.25, 0.0)), "under its centre"
		)
		check_near(float(marks[0][1]), 0.8, 1e-6, "half its longer horizontal side")
	_spread.step(0.5, [], [lit])
	check_eq(marks.size(), 1, "only once")
	lit.free()


## A plank pointing away from the origin whose near end is `gap` m from it
## at `deg` degrees from +x (towards +z).
func _plank_toward(deg: float, gap: float) -> Burnable:
	var a := deg_to_rad(deg)
	var b := _plank(gap)
	b.position = Vector3(cos(a), 0.0, sin(a)) * (gap + 1.0)
	b.rotation.y = -a
	return b


## Game minutes 0 (first step), 29 and 30 (the next spark check).
func _to_first_spark_check(fires: Array, things: Array) -> void:
	for t: float in [0.0, 29.0, 30.0]:
		_now = t
		_spread.step(0.5, fires, things)


func test_spark_chance_grows_with_the_wind() -> void:
	check_eq(_spread.spark_chance(8.0), 0.0, "at the threshold: none")
	check_near(_spread.spark_chance(14.0), 0.5, 1e-6, "halfway up the span")
	check_eq(_spread.spark_chance(40.0), 1.0, "never above 1")


func test_a_spark_lights_one_object_downwind_in_range() -> void:
	var fire := _fire("pit")
	_weather = [Vector3(1.0, 0.0, 0.0), 20.0, 0.0]
	var down := _plank_toward(0.0, 4.0)
	var down_too := _plank_toward(6.0, 4.0)
	var up := _plank_toward(180.0, 4.0)
	var aside := _plank_toward(30.0, 4.0)
	var beyond := _plank_toward(0.0, 7.0)
	_to_first_spark_check([fire], [up, aside, beyond])
	check_eq(_count([up, aside, beyond], Burnable.State.BURNING), 0, "alone: none lit either")
	var things := [down, down_too, up, aside, beyond]
	_now = 0.0
	_spread.step(0.5, [fire], things)
	_now = 29.0
	_spread.step(0.5, [fire], things)
	check_eq(_count(things, Burnable.State.BURNING), 0, "nothing before the check")
	_now = 30.0
	_spread.step(0.5, [fire], things)
	check_eq(_count([down, down_too], Burnable.State.BURNING), 1, "one of the two downwind")
	check_eq(_count([up, aside, beyond], Burnable.State.BURNING), 0, "none upwind, aside or beyond")


func test_no_sparks_in_weak_wind_from_a_small_or_enclosed_fire() -> void:
	var things := [_plank_toward(0.0, 4.0)]
	_weather = [Vector3(1.0, 0.0, 0.0), 8.0, 0.0]
	_to_first_spark_check([_fire("pit")], things)
	check_eq(things[0].state, Burnable.State.IDLE, "wind at the threshold")
	_weather = [Vector3(1.0, 0.0, 0.0), 20.0, 0.0]
	_to_first_spark_check([_fire("shut")], things)
	check_eq(things[0].state, Burnable.State.IDLE, "an enclosed fire")
	var cfg := _cfg()
	cfg.spark_level = 4
	check(_spread.setup(cfg), "a higher spark level")
	_to_first_spark_check([_fire("pit")], things)
	check_eq(things[0].state, Burnable.State.IDLE, "a fire below the spark level")


func test_the_first_step_only_starts_the_spark_count() -> void:
	var fire := _fire("pit")
	_weather = [Vector3(1.0, 0.0, 0.0), 20.0, 0.0]
	var down := _plank_toward(0.0, 4.0)
	for t: float in [45.0, 59.0]:
		_now = t
		_spread.step(0.5, [fire], [down])
	check_eq(down.state, Burnable.State.IDLE, "no check on the first step or before the next")
	_now = 60.0
	_spread.step(0.5, [fire], [down])
	check_eq(down.state, Burnable.State.BURNING, "lit at the next check")


func test_a_ground_flame_reaches_its_own_radius_until_its_end() -> void:
	var g := GroundFlame.new()
	g.reach_m = 0.5
	g.ends_gmin = 30.0
	_root.add_child(g)
	var outs := []
	g.out.connect(func() -> void: outs.append(true))
	var near := _plank(0.4)
	var far := _plank(0.6, true)
	far.position = Vector3(-(0.6 + 1.0), 0.0, 0.0)
	_weather = [Vector3.RIGHT, 20.0, 0.0]  # a gale: no ring, still its own reach
	for i in 16:
		_spread.step(0.5, [], [near, far], [g])
	check_eq(near.state, Burnable.State.BURNING, "0.4 m: lit at 8 s")
	check_eq(far.state, Burnable.State.IDLE, "0.6 m: out of its reach")
	check(outs.is_empty() and g.burning, "burning before its end")
	_now = 30.0
	var late := _plank(0.4)
	late.position = Vector3(0.0, 0.0, 0.4 + 0.15)
	_spread.step(0.5, [], [late], [g])
	check(outs.size() == 1 and not g.burning, "out at its end, once")
	for i in 20:
		_spread.step(0.5, [], [late], [g])
	check_eq(outs.size(), 1, "reported once")
	check_eq(late.state, Burnable.State.IDLE, "a flame that is out reaches nothing")


func test_each_frame_steps_the_ground_flames_in_the_tree() -> void:
	var g := GroundFlame.new()
	g.reach_m = 0.5
	g.ends_gmin = 30.0
	_root.add_child(g)
	var near := _plank(0.4)
	for i in 16:
		_spread._process(0.5)
	check_eq(near.state, Burnable.State.BURNING, "found by its group")
