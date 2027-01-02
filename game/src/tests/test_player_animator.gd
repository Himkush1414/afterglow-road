extends TestCase
## PlayerAnimator on a synthetic rig: every clip turns the Hips bone by its
## own angle, so the pose shows which clip plays. Blend positions follow the
## motor's velocity in the view's frame; crouch, jump start, air, land and
## mantle and swim states follow the motor. The held-close clip also turns
## the Chest bone, which only the upper-body retract layer lets through.

const DT := 1.0 / 60.0
const CHEST_DEG := 40.0

var _rig: Node3D
var _skel: Skeleton3D
var _motor: PlayerMotor
var _anim: PlayerAnimator
var _angles := {}


func before_each() -> void:
	_rig = Node3D.new()
	tree.root.add_child(_rig)
	_skel = Skeleton3D.new()
	_skel.name = "GeneralSkeleton"
	_rig.add_child(_skel)
	_skel.owner = _rig
	_skel.unique_name_in_owner = true
	_skel.add_bone("Hips")
	_skel.add_bone("Chest")
	_skel.set_bone_parent(1, 0)
	_motor = PlayerMotor.new()
	_rig.add_child(_motor)
	_anim = PlayerAnimator.new()
	_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig.add_child(_anim)


func after_each() -> void:
	_rig.free()


func _library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var names := PlayerAnimator.clip_names()
	for i in names.size():
		var a := Animation.new()
		var one_shot := names[i] in ["jump_start", "jump_land", "mantle"]
		a.length = 0.2 if one_shot else 1.0
		a.loop_mode = Animation.LOOP_NONE if one_shot else Animation.LOOP_LINEAR
		var t := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(t, NodePath("%GeneralSkeleton:Hips"))
		_angles[names[i]] = 5.0 * (i + 1)
		var q := Quaternion(Vector3.UP, deg_to_rad(_angles[names[i]]))
		a.rotation_track_insert_key(t, 0.0, q)
		a.rotation_track_insert_key(t, a.length, q)
		if names[i] == PlayerAnimator.HELD_CLOSE:
			var c := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(c, NodePath("%GeneralSkeleton:Chest"))
			var cq := Quaternion(Vector3.RIGHT, deg_to_rad(CHEST_DEG))
			a.rotation_track_insert_key(c, 0.0, cq)
			a.rotation_track_insert_key(c, a.length, cq)
		lib.add_animation(names[i], a)
	return lib


func _ready_rig() -> bool:
	var cfg := ContentDB.tuning("movement")
	if not check(_motor.setup(cfg), ", ".join(_motor.errors)):
		return false
	return check(_anim.setup(_motor, _library(), _rig, cfg), ", ".join(_anim.errors))


func _run(seconds: float) -> void:
	for i in roundi(seconds / DT):
		_anim.update_state()
		_anim.advance(DT)


func _hips_deg() -> float:
	return rad_to_deg(_skel.get_bone_pose_rotation(0).get_angle())


func test_setup_names_missing_clips() -> void:
	var cfg := ContentDB.tuning("movement")
	check(not _anim.setup(_motor, AnimationLibrary.new(), _rig, cfg), "empty library refused")
	check(_anim.errors.size() >= 18, "one error per clip: %d" % _anim.errors.size())


func test_blend_follows_velocity_in_the_view_frame() -> void:
	if not _ready_rig():
		return
	var walk := float(ContentDB.tuning("movement").walk_ms)
	_run(0.5)
	check_near(_hips_deg(), _angles.idle, 0.1, "idle at rest")
	_motor.velocity = Vector3(0, 0, -walk)  # yaw 0 faces -Z: forward
	_run(0.5)
	check_near(_hips_deg(), _angles.walk_f, 0.1, "walk forward")
	_motor.yaw = PI * 0.5  # facing -X
	_motor.velocity = Vector3(-walk, 0, 0)
	_run(0.5)
	check_near(_hips_deg(), _angles.walk_f, 0.1, "still forward after turning")
	_motor.velocity = Vector3(0, 0, walk * float(ContentDB.tuning("movement").strafe_mult))
	_run(0.5)
	check_near(_hips_deg(), _angles.walk_l, 0.1, "+Z is the left when facing -X")


func test_crouch_and_jump_states() -> void:
	if not _ready_rig():
		return
	_run(0.3)
	_motor.crouched = true
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.CROUCH, "crouch state")
	check_near(_hips_deg(), _angles.crouch_idle, 0.1, "crouch idle")
	_motor.crouched = false
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.STAND, "back to stand")
	_motor.state = PlayerMotor.State.AIRBORNE
	_motor.jumped.emit()
	_run(0.05)
	check_eq(_anim.current_state(), PlayerAnimator.JUMP_START, "jump start")
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.AIR, "air after the start clip")
	check_near(_hips_deg(), _angles.jump_air, 0.1, "air pose")
	_motor.state = PlayerMotor.State.GROUNDED
	_motor.landed.emit(5.0, 0.0)
	_run(0.05)
	check_eq(_anim.current_state(), PlayerAnimator.JUMP_LAND, "land")
	_run(0.6)
	check_eq(_anim.current_state(), PlayerAnimator.STAND, "stand after landing")


func test_setup_twice_connects_once() -> void:
	if not _ready_rig():
		return
	check(_anim.setup(_motor, _library(), _rig, ContentDB.tuning("movement")), "second setup")
	check_eq(_motor.jumped.get_connections().size(), 1, "one jumped connection")
	check_eq(_motor.landed.get_connections().size(), 1, "one landed connection")


func test_mantle_plays_for_the_mantle_time() -> void:
	if not _ready_rig():
		return
	var mantle_s := float(ContentDB.tuning("movement").mantle_s)
	_run(0.3)
	_motor.state = PlayerMotor.State.MANTLING
	_motor.mantle_started.emit(1.0)
	_run(0.05)
	check_eq(_anim.current_state(), PlayerAnimator.MANTLE, "mantle state")
	# The test clip lasts 0.2 s; stretched to the mantle time it is still
	# playing half way through the mantle.
	_run(mantle_s * 0.5)
	check_eq(_anim.current_state(), PlayerAnimator.MANTLE, "still mantling half way")
	check_near(_hips_deg(), _angles.mantle, 0.1, "mantle pose")
	_motor.state = PlayerMotor.State.GROUNDED
	_run(mantle_s * 0.5 + 0.3)
	check_eq(_anim.current_state(), PlayerAnimator.STAND, "stand after the mantle")


func test_swim_state_blends_by_speed() -> void:
	if not _ready_rig():
		return
	var swim_ms := float(ContentDB.tuning("movement").swim_ms)
	_run(0.3)
	_motor.state = PlayerMotor.State.SWIMMING
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.SWIM, "swim state")
	check_near(_hips_deg(), _angles.swim_idle, 0.1, "still water: swim idle")
	_motor.velocity = Vector3(0, 0, -swim_ms)
	_run(0.5)
	check_near(_hips_deg(), _angles.swim_forward, 0.1, "at swim speed: swim forward")
	_motor.velocity = Vector3.ZERO
	_motor.state = PlayerMotor.State.GROUNDED
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.STAND, "back to stand out of the water")


func test_retract_blends_the_upper_body_to_held_close() -> void:
	if not _ready_rig():
		return
	check_eq(PlayerAnimator.upper_bones(_skel), PackedStringArray(["Chest"]), "upper bones")
	for share: float in [0.0, 0.5, 1.0]:
		_anim.arm_retract = share
		_run(0.3)
		var chest := rad_to_deg(_skel.get_bone_pose_rotation(1).get_angle())
		check_near(chest, CHEST_DEG * share, 0.5, "retract %.1f: chest %.2f" % [share, chest])
		check_near(_hips_deg(), _angles.idle, 0.1, "retract %.1f: hips stay idle" % share)


func test_the_hold_pose_blends_in_and_out() -> void:
	if not _ready_rig():
		return
	var blend_s := float(ContentDB.tuning("movement").anim_blend_s)
	_anim.hold_pose = "tool_1h"
	_anim.update_state(blend_s * 0.5)
	check_near(_anim.hold_amount, 0.5, 1e-4, "half-way after half the blend time")
	_anim.update_state(blend_s)
	check_eq(_anim.hold_amount, 1.0, "in the pose")
	var clip := (_anim.tree_root as AnimationNodeBlendTree).get_node(PlayerAnimator.HOLD_CLIP)
	check_eq((clip as AnimationNodeAnimation).animation, &"hold_tool_1h", "the item's clip")
	check_eq(_anim.get("parameters/hold/blend_amount"), 1.0, "the tree shows it")
	_motor.carry_mode = PlayerMotor.Carry.SHOULDER
	_anim.update_state(blend_s)
	check_eq(_anim.hold_amount, 0.0, "a carried load has its own clips")
	_motor.carry_mode = PlayerMotor.Carry.NONE
	_anim.update_state(blend_s)
	_anim.hold_pose = ""
	_anim.update_state(blend_s)
	check_eq(_anim.hold_amount, 0.0, "empty hands")


func test_carry_states_follow_the_motor() -> void:
	if not _ready_rig():
		return
	var walk := float(ContentDB.tuning("movement").walk_ms)
	_motor.carry_mode = PlayerMotor.Carry.SHOULDER
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.CARRY_SHOULDER, "shoulder carry state")
	check_near(_hips_deg(), _angles.carry_shoulder_idle, 0.1, "carry idle at rest")
	_motor.velocity = Vector3(0, 0, -walk)
	_run(0.5)
	check_near(_hips_deg(), _angles.carry_shoulder_walk, 0.1, "carry walk at walk speed")
	_motor.carry_mode = PlayerMotor.Carry.FRONT
	_motor.velocity = Vector3.ZERO
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.CARRY_FRONT, "front carry state")
	check_near(_hips_deg(), _angles.carry_front_idle, 0.1, "front idle")
	_motor.carry_mode = PlayerMotor.Carry.NONE
	_run(0.5)
	check_eq(_anim.current_state(), PlayerAnimator.STAND, "back to stand")


func test_steps_keep_up_with_a_higher_speed() -> void:
	check_near(PlayerAnimator.pace(4.0, 4.0), 1.0, 1e-6, "as it was made")
	check_near(PlayerAnimator.pace(4.0, 0.0), 1.0, 1e-6, "not known: as it is")
	var quick := PlayerAnimator.pace(8.0, 4.0)
	check(quick > 1.2 and quick < 2.0, "quicker, but longer steps too: %.2f" % quick)
