extends TestCase
## PlayerMotor on slopes: walked smoothly, never as a flight of steps, jumped
## from as on the level, and never left below the land.

const DT := 1.0 / 60.0

var _cfg := {}
var _level: Node3D
var _motor: PlayerMotor


func before_each() -> void:
	_cfg = ContentDB.tuning("movement")
	_level = Node3D.new()
	tree.root.add_child(_level)
	_motor = PlayerMotor.new()
	_level.add_child(_motor)


func after_each() -> void:
	_level.free()


func _ready_motor() -> bool:
	if not check(not _cfg.is_empty(), "content has a movement group"):
		return false
	return check(_motor.setup(_cfg), ", ".join(_motor.errors))


## A static box of `size` centred at `at`, rotated `tilt_deg` about X.
func _box(size: Vector3, at: Vector3, tilt_deg: float = 0.0) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	body.rotation_degrees.x = tilt_deg
	_level.add_child(body)


func _floor() -> void:
	_box(Vector3(400.0, 1.0, 400.0), Vector3(0.0, -0.5, 0.0))


func _run(seconds: float) -> void:
	for i in roundi(seconds / DT):
		_motor.tick(DT)


## Places the motor at `at` and settles it for half a second without intents.
func _place(at: Vector3) -> void:
	await tree.physics_frame
	_motor.global_position = at
	_motor.velocity = Vector3.ZERO
	_motor.move = Vector2.ZERO
	_run(0.5)


func test_walking_uphill_is_smooth_and_no_flight_of_steps() -> void:
	if not _ready_motor():
		return
	var steps := [0]
	_motor.stepped.connect(func(_rise: float) -> void: steps[0] += 1)
	for deg: float in [5.0, 15.0, 25.0, 35.0]:
		var box := _level.get_child_count()
		_box(Vector3(60.0, 1.0, 200.0), Vector3.ZERO, deg)
		var rise := tan(deg_to_rad(deg))
		var top := 0.5 / cos(deg_to_rad(deg))
		await _place(Vector3(0.0, top - 20.0 * rise + 0.1, 20.0))
		_motor.move = Vector2(0.0, -1.0)
		_run(0.5)
		steps[0] = 0
		var lo := INF
		var hi := -INF
		var z := _motor.global_position.z
		for i in 60:
			_motor.tick(DT)
			var at := _motor.global_position
			var over := at.y - _motor.step_offset_m - top + at.z * rise
			lo = minf(lo, over)
			hi = maxf(hi, over)
		check_eq(steps[0], 0, "no steps at %d deg" % deg)
		check(hi - lo < 0.005, "%d deg: the eye goes %.3f m up and down" % [deg, hi - lo])
		check(z - _motor.global_position.z > 2.0, "%d deg: gets on" % deg)
		_level.get_child(box).free()


## Highest the feet come over a slope of `deg` in a jump at jog speed uphill.
func _uphill_jump(deg: float) -> float:
	_box(Vector3(60.0, 1.0, 200.0), Vector3.ZERO, deg)
	var rise := tan(deg_to_rad(deg))
	var top_at := func(z: float) -> float: return 0.5 / cos(deg_to_rad(deg)) - z * rise
	await _place(Vector3(0.0, float(top_at.call(20.0)) + 0.1, 20.0))
	_motor.move = Vector2(0.0, -1.0)
	_run(0.6)
	_motor.press_jump()
	var most := 0.0
	for i in 60:
		_motor.tick(DT)
		var at := _motor.global_position
		most = maxf(most, at.y - float(top_at.call(at.z)))
	return most


func test_a_jump_uphill_leaves_the_ground_as_on_the_level() -> void:
	if not _ready_motor():
		return
	var deg := minf(25.0, float(_cfg.walk_slope_deg) - 5.0)
	var most: float = await _uphill_jump(deg)
	var level := pow(float(_cfg.jump_ms), 2.0) / (2.0 * float(_cfg.gravity_ms2))
	check(most > 0.8 * level, "%.2f m over the slope, %.2f on the level" % [most, level])
	check(_motor.grade > deg_to_rad(deg - 4.0), "grade %.1f deg" % rad_to_deg(_motor.grade))


func test_a_body_under_the_land_comes_back_onto_it() -> void:
	if not _ready_motor():
		return
	_floor()
	await _place(Vector3(0.0, 0.05, 0.0))
	_motor.land_at = func(_x: float, _z: float) -> float: return 0.0
	_motor.global_position.y = -3.0
	_motor.tick(DT)
	check(_motor.global_position.y > -0.1, "at %.2f m" % _motor.global_position.y)
	check(absf(_motor.velocity.y) < 1.0, "without a fall")
