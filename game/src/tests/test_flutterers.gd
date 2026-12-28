extends TestCase
## Small winged things over the flowers: where, when, and how they behave.

const CFG := {
	"count": 12,
	"span_m": 0.06,
	"radius_m": 12.0,
	"speed_mps": 1.3,
	"wind_max_ms": 9.0,
	"biomes": [1],
	"colours": ["#FFFFFF", "#FF0000"]
}

var _f: Flutterers
var _on := true


func before_each() -> void:
	_on = true
	# flowers grow on the side x > 0; the ground rises with x
	_f = Flutterers.create(
		CFG,
		func() -> bool: return _on,
		func(at: Vector3) -> bool: return at.x > 0.0,
		func(x: float, _z: float) -> float: return x * 0.1
	)
	tree.root.add_child(_f)
	_f.set_process(false)


func after_each() -> void:
	_f.free()


func _fly(eye: Vector3, seconds: float) -> void:
	for i in int(seconds * 20.0):
		_f.step(0.05, eye)


func test_they_stay_over_the_flowers_around_the_viewer() -> void:
	var eye := Vector3(8.0, 2.4, 0.0)
	_fly(eye, 20.0)
	check(_f.visible)
	var flying := 0
	for one in _f._all:
		check(one.at.x > -0.01, "over the flowers, x %.1f" % one.at.x)
		check(Vector2(one.at.x - 8.0, one.at.z).length() < 12.0 * 1.15 + 0.2)
		var over := one.at.y - one.at.x * 0.1
		check(over > 0.5 and over < 1.8, "%.2f m over the ground" % over)
		flying += int(one.rest_s <= 0.0)
	check(flying > 0 and flying < 12, "%d of 12 fly" % flying)


func test_they_never_leave_a_narrow_bank() -> void:
	_f.grows = func(at: Vector3) -> bool: return absf(at.x) < 1.5
	_fly(Vector3.ZERO, 30.0)
	for one in _f._all:
		check(absf(one.at.x) < 1.51, "over the water at x %.1f" % one.at.x)


func test_they_vanish_at_night_and_away_from_flowers() -> void:
	_fly(Vector3(8.0, 2.4, 0.0), 5.0)
	_on = false
	_fly(Vector3(8.0, 2.4, 0.0), 1.5)
	check(not _f.visible, "gone when it is not their time")
	_on = true
	_fly(Vector3(-40.0, 0.0, 0.0), 1.5)
	check(not _f.visible, "none where no flowers grow")


func test_they_make_off_when_somebody_comes_near() -> void:
	_fly(Vector3(8.0, 2.4, 0.0), 5.0)
	var one := _f._all[0]
	one.at = Vector3(8.5, 1.8, 0.0)
	one.to = one.at
	one.rest_s = 100.0
	_f.step(0.05, Vector3(8.0, 2.4, 0.0))
	check(one.rest_s <= 0.0, "it takes off")
	_fly(Vector3(8.0, 2.4, 0.0), 1.5)
	check(one.at.distance_to(Vector3(8.5, 1.8, 0.0)) > 1.0, "and gets away")
