extends TestCase
## Climbing (10 §4.1): PlayerMotor on slopes between the walking limit and
## climb_max_deg, with the loaded content's "movement" group.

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


func test_a_steep_slope_is_climbed_by_pushing_into_it() -> void:
	if not _ready_motor():
		return
	var angle := (float(_cfg.wall_slope_deg) + float(_cfg.climb_max_deg)) * 0.5
	var a := deg_to_rad(angle)
	_box(Vector3(20.0, 1.0, 60.0), Vector3.ZERO, angle)
	await _place(Vector3(0.0, 0.5 * cos(a) + 0.05, 0.5 * sin(a)))
	_motor.move = Vector2(0.0, -1.0)  # uphill: the box rises toward -Z
	_run(2.0)  # it falls at first and then gets a grip
	var from := _motor.global_position.y
	_run(2.0)
	var up := _motor.global_position.y - from
	check(up > 1.0 and up < 2.0 * float(_cfg.climb_ms), "%.2f m up in 2 s" % up)
	check(_motor.climbing and _motor.climb_steep > 0.5, "climbs, steep")
	_motor.move = Vector2(0.0, 1.0)  # away from the slope
	var y := _motor.global_position.y
	_run(0.5)
	check(not _motor.climbing and _motor.global_position.y < y, "lets go")


func test_climbing_starts_from_the_floor_and_ends_on_top() -> void:
	if not _ready_motor():
		return
	_floor()
	var angle := float(_cfg.climb_max_deg) - 6.0
	var a := deg_to_rad(angle)
	# a bank 3 m high with a flat top, its face toward the body
	var face := 3.0 / sin(a)
	_box(
		Vector3(20.0, 1.0, face),
		Vector3(0.0, 1.5 - 0.5 * cos(a), -2.0 - 1.5 / tan(a) - 0.5 * sin(a)),
		angle
	)
	_box(Vector3(20.0, 3.0, 20.0), Vector3(0.0, 1.5, -2.0 - 3.0 / tan(a) - 10.0))
	await _place(Vector3(0.0, 0.05, 0.0))
	_motor.move = Vector2(0.0, -1.0)
	var climbed := 0
	for i in roundi(6.0 / DT):
		_motor.tick(DT)
		climbed += int(_motor.climbing)
		if _motor.is_on_floor() and _motor.global_position.y > 2.9:
			break  # a fast body would run off the far end
	check(climbed > 60, "%d ticks on hands and feet" % climbed)
	check(_motor.is_on_floor() and _motor.global_position.y > 2.9, "stands on top")


func test_steeper_than_the_climbing_limit_is_a_wall() -> void:
	if not _ready_motor():
		return
	_floor()
	_box(Vector3(20.0, 1.0, 20.0), Vector3(0.0, 6.0, -5.0), float(_cfg.climb_max_deg) + 8.0)
	await _place(Vector3(0.0, 0.05, 0.0))
	_motor.move = Vector2(0.0, -1.0)
	_run(3.0)
	check(_motor.global_position.y < 0.3 and not _motor.climbing, "stays below")
