extends TestCase
## Arm shiver (10 §2 rule 9, Q-183): arm bones turn by bounded noise after
## the animation; other bones and amount 0 leave the pose untouched.

var _skel: Skeleton3D
var _shiver: Shiver


func before_each() -> void:
	_skel = Skeleton3D.new()
	tree.root.add_child(_skel)
	var bones := [["Hips", -1], ["LeftUpperArm", 0], ["LeftLowerArm", 1], ["RightHand", 0]]
	for b: Array in bones:
		var i := _skel.get_bone_count()
		_skel.add_bone(b[0])
		_skel.set_bone_parent(i, b[1])
	_skel.reset_bone_poses()
	_shiver = Shiver.new()
	_skel.add_child(_shiver)


func after_each() -> void:
	_skel.free()


func _angle_deg(bone: String) -> float:
	return rad_to_deg(_skel.get_bone_pose_rotation(_skel.find_bone(bone)).get_angle())


func test_finds_the_arm_bones() -> void:
	check_eq(_shiver.setup(), 3, "two left arm bones and the right hand")


func test_noise_stays_within_the_limit() -> void:
	var worst := 0.0
	for i in 400:
		var n := Shiver.noise(float(i) * 0.013, i % 6, 8.0)
		worst = maxf(worst, maxf(absf(n.x), maxf(absf(n.y), absf(n.z))))
	check(worst <= 1.0 + 1e-6, "within ±1: %.3f" % worst)
	check(worst > 0.5, "it does move: %.3f" % worst)


func test_amount_turns_only_the_arms() -> void:
	_shiver.setup()
	_shiver.max_deg = 2.0
	_shiver.hz = 8.0
	_shiver._process_modification_with_delta(0.05)
	check_eq(_angle_deg("LeftUpperArm"), 0.0, "amount 0: untouched")
	_shiver.amount = 1.0
	_shiver._process_modification_with_delta(0.05)
	var a := _angle_deg("LeftUpperArm")
	check(a > 0.0 and a <= 2.0 * sqrt(3.0) + 1e-4, "arm turned within the limit: %.3f" % a)
	check(_angle_deg("RightHand") > 0.0, "the other side too")
	check_eq(_angle_deg("Hips"), 0.0, "other bones untouched")
