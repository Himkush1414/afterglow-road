extends TestCase
## PlayerMotor's step-up where the ground itself rises: slabs laid into a hill.

const DT := 1.0 / 60.0
## Slope uphill and to the side (degrees), height of the slab's edge over the
## ground (metres), lean of the slab (degrees). The middle three held the body
## while only the first thing met counted.
const CASES := [
	[6.0, 0.0, 0.12, 0.0],
	[12.0, 6.0, 0.2, 5.0],
	[25.0, 6.0, 0.08, 0.0],
	[25.0, 12.0, 0.2, 5.0],
	[15.0, 0.0, 0.1, 0.0],
]


func test_steps_onto_a_slab_that_lies_on_rising_ground() -> void:
	var cfg := ContentDB.tuning("movement")
	if not check(not cfg.is_empty(), "content has a movement group"):
		return
	for case: Array in CASES:
		var level := Node3D.new()
		tree.root.add_child(level)
		var hill := Basis.from_euler(Vector3(deg_to_rad(case[0]), 0.0, deg_to_rad(case[1])))
		_box(level, Vector3(40.0, 1.0, 40.0), Transform3D(hill, -hill.y * 0.5))
		var edge := 1.2 * hill.y.z / hill.y.y  # the ground's height 1.2 m ahead
		var lean := Basis.from_euler(Vector3(deg_to_rad(case[3]), 0.0, 0.0))
		var at := Vector3(0.0, edge + float(case[2]) - 0.3, -1.5)
		_box(level, Vector3(2.0, 0.6, 0.6), Transform3D(lean, at))
		var motor := PlayerMotor.new()
		level.add_child(motor)
		check(motor.setup(cfg), ", ".join(motor.errors))
		await tree.physics_frame
		motor.global_position = Vector3(0.0, 0.1, 0.0)
		for i in roundi(0.5 / DT):
			motor.tick(DT)
		motor.move = Vector2(0.0, -1.0)
		for i in roundi(1.5 / DT):
			motor.tick(DT)
		var z := motor.global_position.z
		check(z < -2.2, "%s: it comes to %.2f m" % [case, z])
		level.free()


func _box(level: Node3D, size: Vector3, place: Transform3D) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	var body := StaticBody3D.new()
	body.add_child(shape)
	body.transform = place
	level.add_child(body)
