extends TestCase
## Sounds of fires (19 §2.3): the loop of a heat, at most the nearest three
## lit fires, and that a fire that goes away is let go.

const SRC := preload("res://src/tests/test_fire_source.gd")
const CFG := {"by_heat": ["small", "steady", "roar"], "catch": "catch", "add": "add"}

var _sounds: FireSounds
var _fires: Array[FireSource] = []


func before_each() -> void:
	_sounds = FireSounds.new()
	tree.root.add_child(_sounds)
	check(_sounds.setup(CFG))


func after_each() -> void:
	_sounds.free()
	for f in _fires:
		if is_instance_valid(f):
			f.free()
	_fires.clear()


func _fire(x: float, state: FireSource.State) -> FireSource:
	var f := FireSource.new()
	check(f.setup(SRC.CFG, "pit"), ", ".join(f.errors))
	f.state = state
	tree.root.add_child(f)
	f.global_position = Vector3(x, 0, 0)
	_fires.append(f)
	return f


func test_loop_by_heat() -> void:
	check_eq(_sounds.event_of(0), "")
	check_eq(_sounds.event_of(1), "small")
	check_eq(_sounds.event_of(3), "roar")
	check_eq(_sounds.event_of(5), "roar", "hotter than the list")


func test_only_the_nearest_lit_fires_are_heard() -> void:
	var out := _fire(1.0, FireSource.State.OUT)
	var far := _fire(40.0, FireSource.State.BURNING)
	for x: float in [30.0, 10.0, 20.0]:
		_fire(x, FireSource.State.EMBERS)
	var got := FireSounds.heard(_fires, Vector3.ZERO)
	check_eq(got.size(), FireSounds.MOST)
	check_eq(got[0], _fires[3], "the nearest first")
	check(not out in got and not far in got, "not the one that is out, nor the fourth")


func test_a_fire_that_goes_is_forgotten() -> void:
	var f := _fire(1.0, FireSource.State.LAID)
	_sounds.meet(f)
	_sounds.meet(f)
	check_eq(f.changed.get_connections().size(), 1, "met once")
	f.free()
	check(_sounds._seen.is_empty(), "forgotten")


func test_every_name_is_an_event() -> void:
	var cfg: Dictionary = ContentDB.tuning("audio").get("fire", {})
	if cfg.is_empty():
		return
	for id: String in (cfg.by_heat as Array) + [cfg.catch, cfg.add]:
		check(Audio.has(StringName(id)), id)
