extends TestCase
## Small birds on the ground: where they land, what startles them, when they
## come back.

const CFG := {
	"groups": 1,
	"per_group": 5,
	"spread_m": 2.0,
	"land_m": [12.0, 20.0],
	"away_m": 30.0,
	"shy_m": [4.0, 8.0],
	"speed_mps": 9.0,
	"back_s": [10.0, 10.0],
	"wind_max_ms": 9.0,
	"biomes": [1],
	"backs": ["#604020"],
	"breasts": ["#C0A080"],
	"caps": ["#402010"]
}

var _b: GroundBirds
var _on := true
var _flushes := 0


func before_each() -> void:
	_on = true
	_flushes = 0
	# they like the side x > 0; the ground rises gently with x
	_b = GroundBirds.create(
		CFG,
		func() -> bool: return _on,
		func(at: Vector3) -> bool: return at.x > 0.0,
		func(x: float, _z: float) -> float: return x * 0.1
	)
	_b.flushed.connect(func(_at: Vector3) -> void: _flushes += 1)
	tree.root.add_child(_b)
	_b.set_process(false)


func after_each() -> void:
	_b.free()


func _wait(eye: Vector3, seconds: float) -> void:
	for i in int(seconds * 20.0):
		_b.step(0.05, eye)


func _shown() -> int:
	return _b._groups[0].birds.filter(func(b: GroundBirds.Bird) -> bool: return b.shown).size()


func test_a_group_lands_and_stays_on_the_ground() -> void:
	var eye := Vector3(0.0, 1.7, 0.0)
	_wait(eye, 30.0)
	check_eq(_shown(), 5, "all have come")
	check(_b.visible)
	var group := _b._groups[0]
	check_eq(group.doing, GroundBirds.Doing.DOWN)
	check(group.middle.x > 0.0, "where it suits them")
	_wait(eye, 20.0)
	for b in group.birds:
		check(not b.flying)
		var over := b.at.y - b.at.x * 0.1
		check(over > -0.02 and over < 0.12, "on the ground or in a hop: %.2f" % over)
		check(b.at.distance_to(group.middle) < 2.8, "with its group")
	check_eq(_flushes, 0, "nobody came near")


func test_all_take_off_when_somebody_comes_close_and_return_later() -> void:
	_wait(Vector3(0.0, 1.7, 0.0), 30.0)
	var group := _b._groups[0]
	var eye := group.middle + Vector3(0.0, 1.7, 0.0)
	_b.step(0.05, eye)
	check_eq(_flushes, 1, "one alarm for the group")
	check_eq(group.doing, GroundBirds.Doing.GOING)
	_wait(eye, 1.5)
	for b in group.birds:
		check(b.at.y - eye.y > 0.5 and b.at.distance_to(eye) > 4.0, "up and away: %s" % b.at)
	_wait(eye, 8.0)
	check_eq(_shown(), 0, "out of sight")
	check(not _b.visible)
	_wait(Vector3(30.0, 4.7, 0.0), 30.0)
	check_eq(_shown(), 5, "they come again")


func test_a_runner_startles_them_sooner() -> void:
	_b.step(0.05, Vector3.ZERO)
	check_near(_b.shy_m(), 4.0, 1e-6, "standing still")
	for i in 60:
		_b.step(0.05, Vector3(0.3 * i, 0.0, 0.0))  # 6 m/s
	check_near(_b.shy_m(), 8.0, 1e-6, "running")


func test_none_at_night_and_they_leave_at_dusk() -> void:
	_on = false
	_wait(Vector3.ZERO, 30.0)
	check_eq(_shown(), 0, "none came at night")
	_on = true
	_wait(Vector3.ZERO, 30.0)
	check_eq(_shown(), 5)
	_on = false
	_wait(Vector3.ZERO, 10.0)
	check_eq(_shown(), 0, "they flew off to sleep")


func test_the_mesh_is_small() -> void:
	var m := GroundBirds.bird_mesh()
	check(m.get_faces().size() / 3 < 150, "%d triangles" % (m.get_faces().size() / 3))
	check_near(m.get_aabb().position.y, 0.0, 1e-3, "it stands on its feet")
