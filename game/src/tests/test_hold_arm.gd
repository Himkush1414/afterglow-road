extends TestCase
## HoldArm on a synthetic arm: the hand reaches its target and turns
## with the view, a target out of reach moves the shoulder, half the amount
## goes half-way, amount 0 leaves the pose alone; the left arm bends the
## other way.

const SHOULDER := Vector3(-0.2, 1.4, 0.0)
const BONE_M := 0.25

var _skel: Skeleton3D
var _arm: HoldArm
var _hand := Transform3D.IDENTITY
var _shoulder := Vector3.ZERO


func before_each() -> void:
	_skel = Skeleton3D.new()
	tree.root.add_child(_skel)
	for i in HoldArm.BONES.size():
		_skel.add_bone("Right" + HoldArm.BONES[i])
		_skel.set_bone_parent(i, i - 1)
		var at := SHOULDER if i == 0 else Vector3(0.0, -BONE_M, 0.0)
		_skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, at))
	_skel.reset_bone_poses()
	_arm = HoldArm.new()
	_skel.add_child(_arm)
	# Modified poses last only until the skin is drawn: read them here.
	_arm.modification_processed.connect(
		func() -> void:
			_hand = _skel.get_bone_global_pose(2)
			_shoulder = _skel.get_bone_global_pose(0).origin
	)


func after_each() -> void:
	_skel.free()


func _solve(target: Vector3, amount: float, pitch := 0.0) -> void:
	_arm.target = target
	_arm.amount = amount
	_arm.pitch = pitch
	for i in 3:
		await tree.process_frame


func test_the_hand_reaches_its_target() -> void:
	if not check(_arm.setup(), "arm found"):
		return
	for target: Vector3 in [Vector3(-0.2, 1.4, 0.33), Vector3(-0.1, 1.7, 0.2)]:
		await _solve(target, 1.0, 0.5)
		check_near(_hand.origin.distance_to(target), 0.0, 1e-3, "hand at %s" % target)
		var up := _hand.basis * Vector3.BACK
		check_near(atan2(up.y, up.z), 0.5, 1e-3, "turned up with the view")


func test_out_of_reach_half_way_and_off() -> void:
	if not check(_arm.setup(), "arm found"):
		return
	var far := SHOULDER + Vector3(0.0, 0.0, 0.8)
	await _solve(far, 1.0)
	check_near(_hand.origin.distance_to(far), 0.0, 1e-3, "still at the target: %s" % _hand.origin)
	check_near(_shoulder.distance_to(far), 2.0 * BONE_M, 0.005, "with a straight arm")
	var rest := SHOULDER + Vector3(0.0, -2.0 * BONE_M, 0.0)
	var target := Vector3(-0.2, 1.3, 0.3)
	await _solve(target, 0.5)
	var middle := rest.lerp(target, 0.5)
	check_near(_hand.origin.distance_to(middle), 0.0, 1e-3, "half-way: %s" % _hand.origin)
	await _solve(target, 0.0)
	_hand = _skel.get_bone_global_pose(2)
	check_near(_hand.origin.distance_to(rest), 0.0, 1e-4, "off: pose untouched")


func test_the_left_arm_mirrors_the_right() -> void:
	check(not _arm.setup("Left"), "this rig has no left arm")
	for i in HoldArm.BONES.size():
		_skel.set_bone_name(i, "Left" + HoldArm.BONES[i])
	if not check(_arm.setup("Left"), "arm found"):
		return
	var target := Vector3(-0.2, 1.4, 0.33)
	await _solve(target, 1.0)
	check_near(_hand.origin.distance_to(target), 0.0, 1e-3, "the hand at its target")
	var right := HoldArm.elbow_of(Vector3.ZERO, Vector3(0, 0, 0.3), BONE_M, BONE_M)
	var left := HoldArm.elbow_of(Vector3.ZERO, Vector3(0, 0, 0.3), BONE_M, BONE_M, _arm._elbow)
	check(left.distance_to(right * Vector3(-1, 1, 1)) < 1e-5, "elbow out to the other side")


func test_a_skeleton_without_arms_is_refused() -> void:
	var bare := Skeleton3D.new()
	tree.root.add_child(bare)
	var arm := HoldArm.new()
	bare.add_child(arm)
	check(not arm.setup(), "refused")
	bare.free()


func test_the_shoulder_follows_the_view() -> void:
	if not check(_arm.setup(), "arm found"):
		return
	var eye := Vector3(0.0, 1.65, 0.0)
	var by := Basis(Vector3.RIGHT, deg_to_rad(70.0))
	_arm.lean = Transform3D(by, eye - by * eye)
	var target := eye + by * Vector3(-0.2, -0.27, 0.3)
	await _solve(target, 1.0)
	check_near(_hand.origin.distance_to(target), 0.0, 1e-3, "the hand is where it was")
	check_near(_shoulder.distance_to(_arm.lean * SHOULDER), 0.0, 1e-3, "the shoulder went along")
	await _solve(target, 0.0)
	check_near(_shoulder.distance_to(SHOULDER), 0.0, 1e-3, "not without anything to hold")
	_arm.reach = 1.0
	await _solve(target, 0.0)
	check_near(_shoulder.distance_to(_arm.lean * SHOULDER), 0.0, 1e-3, "but while it reaches")
