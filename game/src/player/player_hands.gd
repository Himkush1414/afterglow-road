class_name PlayerHands
extends Node
## The player's hands on the body skeleton (10 §2 rule 5): a held item hangs
## from the right-hand bone with a per-held_pose offset (its grip_r marker
## at that offset); in two-handed poses the left hand is put on the item's
## grip_l marker by two-bone IK; a reach moves the right hand to a target by
## IK over reach_s (smoothstep), emits `reached` at contact (the action
## happens then) and returns over reach_s. IK blends over the animated pose
## by its influence. Each arm's IK bends its elbow toward a pole below,
## outside and behind the shoulder (TwoBoneIK3D does nothing without a pole
## node in 4.7). The left hand can hold one item of its own (the off-hand
## torch, 12 §7) at the pose's offset mirrored across the body's x axis.
## The first-person view does not draw the body's arms: sleeves on the arm
## bones do ("sleeve": wrist, elbow and shoulder radius, colour, folds), or a
## cuff closes each wrist ("cuff": radius_m, length_m, colour); none without.
## Numbers: the "hands" tuning group.

## The right hand touches the reach target.
signal reached

const KEYS: Array[String] = ["reach_s", "held_offsets", "two_handed_poses"]
const RIGHT_ARM: Array[String] = ["RightUpperArm", "RightLowerArm", "RightHand"]
const LEFT_ARM: Array[String] = ["LeftUpperArm", "LeftLowerArm", "LeftHand"]
const GRIP_R := "grip_r"
const GRIP_L := "grip_l"
## Elbow pole from the shoulder, skeleton space (bodies face +Z): outward,
## down, behind, metres.
const POLE_OUT_M := 0.2
const POLE_DOWN_M := 0.5
const POLE_BACK_M := 0.4

var errors: PackedStringArray = []
var skeleton: Skeleton3D
## The item in the right hand (in the left one while `held_in_left`), or null.
var held: Node3D
var held_pose := ""
## The held item is a bow: the left hand has it, the right one is free.
var held_in_left := false
## The held item's working edge from its grip (ToolView.edge_of).
var held_edge := Vector3.ZERO
## The item in the left hand, or null.
var held_left: Node3D
## The solver that keeps the right hand in the view; its shoulder goes along
## with the view while the hand reaches. Null: the shoulder stays.
var arm: HoldArm
## The sleeves of both arms (first person only).
var _sleeves: Array[MeshInstance3D] = []
var _right_pole := Vector3.ZERO

var _cfg := {}
var _right_ik: TwoBoneIK3D
var _left_ik: TwoBoneIK3D
var _reach_target: Node3D
var _attach: BoneAttachment3D
var _attach_left: BoneAttachment3D
## Reach: 0 idle, 1 going out, 2 coming back; _t in 0..1 within the phase.
var _phase := 0
var _t := 0.0
var _left_placed := false
## Where the held item is gripped, in its frame; read once, since its parts
## may move (a sling).
var _held_grip := Transform3D.IDENTITY


## Works on `skel` (a humanoid profile skeleton) with the "hands" tuning
## group; false with `errors`.
func setup(skel: Skeleton3D, cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("hands: missing %s" % key)
	if skel == null:
		errors.append("hands: no skeleton")
	else:
		for bone: String in RIGHT_ARM + LEFT_ARM:
			if skel.find_bone(bone) < 0:
				errors.append("hands: skeleton has no %s" % bone)
	if not errors.is_empty():
		return false
	skeleton = skel
	_cfg = cfg
	_reach_target = Node3D.new()
	_reach_target.name = "ReachTarget"
	_reach_target.top_level = true
	skeleton.add_child(_reach_target)
	_attach = BoneAttachment3D.new()
	_attach.name = "RightHandAttachment"
	skeleton.add_child(_attach)
	_attach.bone_name = RIGHT_ARM[2]
	_attach_left = BoneAttachment3D.new()
	_attach_left.name = "LeftHandAttachment"
	skeleton.add_child(_attach_left)
	_attach_left.bone_name = LEFT_ARM[2]
	if _cfg.has("sleeve"):
		for bones: Array[String] in [RIGHT_ARM, LEFT_ARM]:
			_add_sleeve(bones, _cfg.sleeve)
	elif _cfg.has("cuff"):
		for hand: BoneAttachment3D in [_attach, _attach_left]:
			hand.add_child(_cuff(_cfg.cuff))
	_right_ik = _arm_ik("RightArmIK", RIGHT_ARM, _reach_target)
	_right_pole = _pole_of(_right_ik).position
	_left_ik = _arm_ik("LeftArmIK", LEFT_ARM, null)
	return true


## Starts a reach to `target` (global); false while a reach is under way.
func reach(target: Vector3) -> bool:
	if _phase != 0:
		return false
	_reach_target.global_position = target
	_phase = 1
	_t = 0.0
	return true


## True while a reach is going out or coming back.
func is_reaching() -> bool:
	return _phase != 0


## Puts `item` in the right hand (or, `in_left`, in the left one) in `pose` (a
## held_pose id); false with `errors` for an unknown pose. A held item is
## released first.
func hold(item: Node3D, pose: String, pointed := false, in_left := false) -> bool:
	errors.clear()
	var offsets: Dictionary = _cfg.held_offsets
	if not offsets.has(pose):
		errors.append("hands: no held offset for pose '%s'" % pose)
		return false
	release()
	held_in_left = in_left
	_place(item, held_offset(pose), _attach_left if in_left else _attach)
	held = item
	held_pose = pose
	_held_grip = _grip_of(item)
	held_edge = ToolView.edge_of(item, item.transform * _held_grip, pointed)
	var grip_l := item.find_child(GRIP_L, true, false) as Node3D
	if grip_l and pose in (_cfg.two_handed_poses as Array):
		_left_ik.set_target_node(0, _left_ik.get_path_to(grip_l))
		_left_ik.influence = 1.0
	_update_left_ik()
	return true


## Puts `item` in the left hand in `pose`: the right hand's offset for the
## pose mirrored across x; false with `errors` for an unknown pose. A held
## left item is released first.
func hold_left(item: Node3D, pose: String) -> bool:
	errors.clear()
	if not (_cfg.held_offsets as Dictionary).has(pose):
		errors.append("hands: no held offset for pose '%s'" % pose)
		return false
	release_left()
	_place(item, mirror_x(offset(pose)), _attach_left)
	held_left = item
	return true


## Lets go of the left item (removed from the hand and returned).
func release_left() -> Node3D:
	var item := held_left
	if item != null:
		_attach_left.remove_child(item)
	held_left = null
	return item


## Turns the hand by `turn` radians about the handle of what it holds: the
## item stays where the hand's owner puts its grip (ToolView.hand_turn).
func turn_held(turn: float) -> void:
	if held != null:
		var grip := held_offset(held_pose) * Transform3D(Basis(Vector3.UP, -turn), Vector3.ZERO)
		held.transform = grip * _held_grip.affine_inverse()


## `t` mirrored across the x axis (a right-hand offset made a left one).
static func mirror_x(t: Transform3D) -> Transform3D:
	var m := Basis.from_scale(Vector3(-1.0, 1.0, 1.0))
	return Transform3D(m * t.basis * m, Vector3(-t.origin.x, t.origin.y, t.origin.z))


## The hand-bone offset of `pose` (held_offsets: x, y, z m, then degrees).
func offset(pose: String) -> Transform3D:
	var o: Array = _cfg.held_offsets[pose]
	var rot := Vector3(float(o[3]), float(o[4]), float(o[5])) * (PI / 180.0)
	return Transform3D(Basis.from_euler(rot), Vector3(float(o[0]), float(o[1]), float(o[2])))


## The offset of `pose` for the hand that has the held item.
func held_offset(pose: String) -> Transform3D:
	return mirror_x(offset(pose)) if held_in_left else offset(pose)


## Hangs `item` from `attach` with its grip_r marker at `offset`.
func _place(item: Node3D, offset: Transform3D, attach: BoneAttachment3D) -> void:
	item.transform = offset * _grip_of(item).affine_inverse()
	ItemLook.in_view(item)
	attach.add_child(item)


## Where `item` is held (its grip_r marker), in its own frame.
static func _grip_of(item: Node3D) -> Transform3D:
	var grip_r := item.find_child(GRIP_R, true, false) as Node3D
	return _local_to(item, grip_r) if grip_r else Transform3D.IDENTITY


## Lets go of the held item (it is removed from the hand and returned).
func release() -> Node3D:
	var item := held
	if item != null:
		item.get_parent().remove_child(item)
	held = null
	held_pose = ""
	held_in_left = false
	_left_ik.influence = 0.0
	_left_ik.set_target_node(0, NodePath())
	_update_left_ik()
	return item


## Leaves the left arm to its holder (`placed`: a swing tool's view places
## it) or to the IK of a two-handed pose.
func place_left(placed: bool) -> void:
	if placed != _left_placed:
		_left_placed = placed
		_update_left_ik()


## An IK without influence is switched off: it would still put last frame's
## arm in place of what the modifiers before it did.
func _update_left_ik() -> void:
	_left_ik.active = _left_ik.influence > 0.0 and not _left_placed


func _process(delta: float) -> void:
	if _phase != 0:
		advance(delta)


## Moves the reach on by `delta` seconds (called from _process).
func advance(delta: float) -> void:
	_t = minf(1.0, _t + delta / float(_cfg.reach_s))
	var s := smoothstep(0.0, 1.0, _t)
	_right_ik.active = true
	_right_ik.influence = s if _phase == 1 else 1.0 - s
	_lean_reach()
	if _t < 1.0:
		return
	if _phase == 1:
		_phase = 2
		_t = 0.0
		reached.emit()
	else:
		_phase = 0
		_right_ik.influence = 0.0
		_right_ik.active = false
		_lean_reach()


## The shoulder and the elbow of the reaching arm go along with the view.
func _lean_reach() -> void:
	if arm == null:
		return
	arm.reach = _right_ik.influence
	_pole_of(_right_ik).position = _right_pole.lerp(arm.lean * _right_pole, arm.reach)


## Shows the sleeves of the hands that are drawn (PlayerBody.hands_shown).
func show_sleeves(share: Vector2) -> void:
	for part in _sleeves:
		if is_instance_valid(part):
			var left := String(part.get_parent().name).begins_with("Left")
			part.visible = (share.x if left else share.y) > 0.5


## A sleeve from the shoulder to the elbow and one on to the wrist.
func _add_sleeve(bones: Array[String], cfg: Dictionary) -> void:
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(str(cfg.colour))
	cloth.vertex_color_use_as_albedo = true
	cloth.roughness = 0.95
	cloth.metallic_specular = 0.2
	var radii: Array[float] = [float(cfg.shoulder_m), float(cfg.elbow_m), float(cfg.wrist_m)]
	for i in 2:
		var from := skeleton.find_bone(bones[i])
		var to := skeleton.find_bone(bones[i + 1])
		var way := skeleton.get_bone_global_rest(from).affine_inverse()
		var end := way * skeleton.get_bone_global_rest(to).origin
		var part := MeshInstance3D.new()
		part.name = "Sleeve"
		var over := float(cfg.over_wrist_m) if i == 1 else 0.0
		part.mesh = Sleeve.build(
			end.length() + over, radii[i], radii[i + 1], float(cfg.fold_m), i == 1, i
		)
		part.basis = Basis(Quaternion(Vector3.UP, end.normalized()))
		(part.mesh as ArrayMesh).surface_set_material(0, cloth)
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var at := BoneAttachment3D.new()
		at.name = bones[i] + "Sleeve"
		skeleton.add_child(at)
		at.bone_name = bones[i]
		ItemLook.in_view(part)
		at.add_child(part)
		_sleeves.append(part)


## A rounded band around the wrist; the hand's bone starts there and points
## to the fingers.
static func _cuff(cfg: Dictionary) -> MeshInstance3D:
	var band := CapsuleMesh.new()
	band.radius = float(cfg.radius_m)
	band.height = maxf(float(cfg.length_m), 2.0 * band.radius)
	band.radial_segments = 16
	band.rings = 4
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(str(cfg.colour))
	cloth.roughness = 0.95
	band.material = cloth
	var cuff := MeshInstance3D.new()
	cuff.name = "Cuff"
	cuff.mesh = band
	cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cuff.position.y = -band.height * 0.5 + band.radius * 0.5
	ItemLook.in_view(cuff)
	return cuff


func _arm_ik(ik_name: String, bones: Array[String], target: Node3D) -> TwoBoneIK3D:
	var shoulder := skeleton.get_bone_global_rest(skeleton.find_bone(bones[0])).origin
	var pole := Node3D.new()
	pole.name = ik_name + "Pole"
	pole.position = (shoulder + Vector3(signf(shoulder.x) * POLE_OUT_M, -POLE_DOWN_M, -POLE_BACK_M))
	skeleton.add_child(pole)
	var ik := TwoBoneIK3D.new()
	ik.name = ik_name
	skeleton.add_child(ik)
	ik.set_setting_count(1)
	ik.set_pole_node(0, ik.get_path_to(pole))
	ik.set_root_bone_name(0, bones[0])
	ik.set_middle_bone_name(0, bones[1])
	ik.set_end_bone_name(0, bones[2])
	if target != null:
		ik.set_target_node(0, ik.get_path_to(target))
	ik.influence = 0.0
	ik.active = false
	return ik


static func _pole_of(ik: TwoBoneIK3D) -> Node3D:
	return ik.get_node(ik.get_pole_node(0)) as Node3D


## `node`'s transform relative to `ancestor`, from local transforms.
static func _local_to(ancestor: Node, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != ancestor and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t
