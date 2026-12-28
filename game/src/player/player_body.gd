class_name PlayerBody
extends Node3D
## The player's one full-body rig (10 §2 rules 1, 3, 4, 11): the imported
## body scene, top_level with no physics interpolation of its own, placed
## every rendered frame (after PlayerCamera) at the motor's interpolated
## position with the view's render-rate yaw, animated by PlayerAnimator,
## its chest pitched by a share of the view pitch (SpinePitch, after the
## animation). The first-person camera draws only the segments listed in
## `first_person_segments` (the hands); the shader leaves the others out for
## that camera only, so mirrors and shadows keep the whole body. Every
## surface gets the body shader (10 §2 rule 5): camera-space drawing for the
## main camera through a per-mesh view_local matrix built from local
## transforms only; garments draw both faces (open ends, Q-124).
## Mirrors show a faceless dummy (Q-275): every surface in `dummy_colour`, a
## smooth head instead of face, eyes and hair; an empty colour shows the look.
## A sphere swept forward from the chest each physics tick gives
## `arm_retract` (10 §2 rule 6), which blends the arms toward the held-close
## pose so hands and tools stay out of walls.
## Numbers and the list of segments: the "body" tuning group.

## The body model was replaced (swap_rig): users of the skeleton re-attach.
signal rig_changed
## The own camera now draws this much of the left (x) and right (y) hand.
signal hands_shown(share: Vector2)

## After PlayerCamera (-30), before the mirror camera (10 §2 rule 11).
const PROCESS_PRIORITY := -20
## Render layer (1-based) that only the player's own camera lacks: the body
## shader knows that camera by it (10 §2 rule 4). No mesh is on it, because
## the engine drops the shadow of a mesh the camera's mask leaves out.
const VIEW_MARK_LAYER := 2
const KEYS: Array[String] = [
	"chest_pitch_share",
	"wall_cast_m",
	"wall_cast_radius_m",
	"first_person_segments",
	"dummy_colour",
	"hold_view_m",
	"swing_draw",
	"swing_strike"
]
## How far bare hands follow a swing on past its strike (1: the strike).
const FIST_FOLLOW := 1.25
## A hand comes into the view or leaves it in this time (s).
const SHOW_S := 0.15
const SKIN_PREFIX := "skin_"
const EYES_MESH := "eyes"
const HEAD_MESH := "skin_head"
const DUMMY_HEAD := "dummy_head"
## The skin that reddens in the cold (10 §2 rule 9).
const HANDS_MESH := "skin_hands"
const FEEDBACK_KEYS: Array[String] = [
	"cold_below",
	"flush_max",
	"flush_colour",
	"wet_above",
	"wet_roughness",
	"shiver_deg",
	"shiver_hz"
]
const BODY_SHADER := preload("res://shaders/body.gdshader")
const BODY_DOUBLE_SHADER := preload("res://shaders/body_double.gdshader")

var errors: PackedStringArray = []
var motor: PlayerMotor
var view: PlayerCamera
var rig: Node3D
var skeleton: Skeleton3D
var animator: PlayerAnimator
var spine: SpinePitch
var hold_arm: HoldArm
var support_arm: HoldArm
## The arms of a swimmer, in place of what the hands do on land.
var swim := SwimStroke.new()
## How held things move against the view.
var sway := ViewSway.new()
## Returns the swing under way as ToolSwing.motion does; unset: no swings.
var swing_motion := Callable()
## Returns the right hand's place in the view while it holds a swing tool, or
## null (PlayerTools.hand_in_view); unset: the plain hold.
var hand_view := Callable()
## The same for the left hand on a swing tool's handle
## (PlayerTools.support_in_view).
var support_view := Callable()
## Returns which hands do something, x the left and y the right one (1 or 0);
## unset: both. The player's own camera draws only those: a hand that hangs
## at the side would show its open sleeve when one looks down.
var hands_in_use := Callable()
var shiver: Shiver
## 0 (nothing within the wall cast) .. 1 (touching): how far the arms pull in.
var arm_retract := 0.0
## Extra rig yaw in radians (the mirror screen's body turn); the head is
## turned back by the same angle so it keeps facing the view.
var turn_offset := 0.0

var _head_bone := -1
var _chest_bone := -1
var _cast_query: PhysicsShapeQueryParameters3D
var _cast_m := 0.0
var _hold_point := Vector3.ZERO  # the holding hand in the view
# How a swing moves it: x, y, z in the view (m), w the turn up (radians).
var _swayed := Transform3D.IDENTITY
var _swing_draw := Vector4.ZERO
var _swing_strike := Vector4.ZERO
## Body meshes and their body-shader materials (one per surface).
var _meshes: Array[MeshInstance3D] = []
var _materials: Array[Array] = []
var _library: AnimationLibrary
var _movement := {}
var _cfg := {}
var _rig_path := ""
## Base-outfit garment ids (customization outfit), from the last appearance.
var _outfit_ids: Array = []
## Wearable garment id -> its colours; worn garment id -> colour variant.
var _garment_colours := {}
var _worn := {}
var _feedback := {}
var _flush := -1.0  # last flush set on the hands; -1: not yet on these materials
var _shown := Vector2.ONE  # how much of the hands the own camera draws
var _wet := -1.0  # last wet sheen set on the body; -1: not yet on these materials


## Builds the rig from `rig_scene` (a body scene holding %GeneralSkeleton)
## following `body` and `camera`; `movement`, `cfg`: the "movement" and
## "body" tuning groups. False with `errors`.
func setup(
	body: PlayerMotor,
	camera: PlayerCamera,
	rig_scene: PackedScene,
	library: AnimationLibrary,
	movement: Dictionary,
	cfg: Dictionary
) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("body: missing %s" % key)
	if body == null or camera == null or rig_scene == null:
		errors.append("body: needs a motor, a camera and a rig scene")
	if not errors.is_empty():
		return false
	motor = body
	view = camera
	_library = library
	_movement = movement
	_cfg = cfg
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = PROCESS_PRIORITY
	_cast_m = float(cfg.wall_cast_m)
	_hold_point = Vector3(
		float(cfg.hold_view_m[0]), float(cfg.hold_view_m[1]), float(cfg.hold_view_m[2])
	)
	var sphere := SphereShape3D.new()
	sphere.radius = float(cfg.wall_cast_radius_m)
	_swing_draw = _view_move(cfg.swing_draw)
	_swing_strike = _view_move(cfg.swing_strike)
	_cast_query = PhysicsShapeQueryParameters3D.new()
	_cast_query.shape = sphere
	_cast_query.exclude = [motor.get_rid()]
	view.cull_mask &= ~view_mark_mask()
	view.head_offset = head_offset
	if not _build_rig(rig_scene):
		return false
	update_body()
	return true


## Replaces the body model (another body type) keeping everything else;
## emits rig_changed (hands and other users of the skeleton re-attach).
func swap_rig(rig_scene: PackedScene) -> bool:
	errors.clear()
	if rig_scene == null:
		errors.append("body: no rig scene")
		return false
	if rig != null:
		remove_child(rig)
		rig.queue_free()
	if animator != null:
		remove_child(animator)
		animator.queue_free()
	if not _build_rig(rig_scene):
		return false
	update_body()
	rig_changed.emit()
	return true


func _build_rig(rig_scene: PackedScene) -> bool:
	rig = rig_scene.instantiate() as Node3D
	_rig_path = rig_scene.resource_path
	add_child(rig)
	var found := rig.find_children("*", "Skeleton3D", true, false)
	skeleton = found[0] as Skeleton3D if not found.is_empty() else null
	_head_bone = skeleton.find_bone("Head") if skeleton else -1
	if skeleton == null or _head_bone < 0:
		errors.append("body: rig has no skeleton with a Head bone")
		return false
	_chest_bone = skeleton.find_bone("Chest")
	_meshes.clear()
	_materials.clear()
	_flush = -1.0
	_wet = -1.0
	_collect_meshes()
	if String(_cfg.dummy_colour) != "":
		_add_dummy_head()
	spine = SpinePitch.new()
	skeleton.add_child(spine)
	if not spine.setup(float(_cfg.chest_pitch_share)):
		errors.append("body: rig has no Chest bone")
		return false
	hold_arm = HoldArm.new()
	skeleton.add_child(hold_arm)
	hold_arm.setup()  # a rig without arms has nothing to hold with
	support_arm = HoldArm.new()
	skeleton.add_child(support_arm)
	support_arm.setup("Left")
	shiver = Shiver.new()
	skeleton.add_child(shiver)
	shiver.setup()
	_configure_shiver()
	animator = PlayerAnimator.new()
	add_child(animator)
	if not animator.setup(motor, _library, rig, _movement):
		errors.append_array(animator.errors)
		return false
	return true


## Applies `look` (an Appearance dictionary, already validated) with the
## customization data `cust` (11 §3-§4): body type (rig swap), build and
## face shape keys, skin, eye, hair and outfit tints, the chosen hair and
## facial hair only, skin hidden under garments. Returns the missing
## resources (empty when everything was found).
func apply_appearance(look: Dictionary, cust: Dictionary) -> PackedStringArray:
	var missing: PackedStringArray = []
	var path := String((cust.get("body_scenes", {}) as Dictionary).get(look.body, ""))
	if path != _rig_path:
		var scene := load(path) as PackedScene if ResourceLoader.exists(path) else null
		if scene == null:
			missing.append("body scene for %s" % look.body)
		elif not swap_rig(scene):
			missing.append_array(errors)
	var build_key := String((cust.builds as Dictionary).get(look.build, ""))
	var face_key := "face_%d" % (int(look.face) + 1)
	var hair_mesh := "hair_" + String(look.hair)
	var beard_mesh := "facial_hair_" + String(look.facial_hair)
	var hair_tint := Color.from_string(
		String(cust.hair_colours[int(look.hair_colour)]), Color.WHITE
	)
	var skin_tint := Color.from_string(String(cust.skin_tones[int(look.skin)]), Color.WHITE)
	var eye_tint := Color.from_string(String(cust.eye_colours[int(look.eye_colour)]), Color.WHITE)
	var garments := {}
	var outfit: Array = cust.outfit
	for i in outfit.size():
		var g: Dictionary = outfit[i]
		var idx := (
			int((look.outfit_colours as PackedInt32Array)[i])
			if i < look.outfit_colours.size()
			else 0
		)
		garments[String(g.garment)] = Color.from_string(String(g.colours[idx]), Color.WHITE)
	var found := {"build": build_key == "", "face": int(look.face) == 0}
	var names := {}
	for i in _meshes.size():
		var m := _meshes[i]
		var n := String(m.name)
		names[n] = true
		var shapes := m.mesh as ArrayMesh  # null for the dummy head
		for k: int in shapes.get_blend_shape_count() if shapes else 0:
			var key := String(shapes.get_blend_shape_name(k))
			if key.begins_with("build_"):
				m.set_blend_shape_value(k, 1.0 if key == build_key else 0.0)
				found.build = found.build or key == build_key
			elif key.begins_with("face_"):
				m.set_blend_shape_value(k, 1.0 if key == face_key else 0.0)
				found.face = found.face or key == face_key
		var tint := Color.WHITE
		var has_tint := true
		if n.begins_with(SKIN_PREFIX):
			tint = skin_tint
		elif n == EYES_MESH:
			tint = eye_tint
		elif n.begins_with("facial_hair_"):
			m.visible = n == beard_mesh
			tint = hair_tint
		elif n.begins_with("hair_"):
			m.visible = n == hair_mesh
			tint = hair_tint
		else:
			has_tint = false
			for g: String in garments:
				if n.begins_with(g + "_"):
					tint = garments[g]
					has_tint = true
		if has_tint:
			for mat: ShaderMaterial in _materials[i]:
				mat.set_shader_parameter("albedo", tint)
	if not found.build:
		missing.append("shape key %s" % build_key)
	if not found.face:
		missing.append("shape key %s" % face_key)
	if String(look.hair) != Appearance.NONE and not names.has(hair_mesh):
		missing.append("mesh %s" % hair_mesh)
	if String(look.facial_hair) != Appearance.NONE and not names.has(beard_mesh):
		missing.append("mesh %s" % beard_mesh)
	_outfit_ids = garments.keys()
	_garment_colours = cust.get("garment_colours", {})
	_apply_worn()
	return missing


## Shows the worn garments (11 §4, Q-162): `worn` maps a garment id to its
## colour variant. The wearable ids and their colours come with the
## appearance (customization `garment_colours`). Meshes <id>_<segment> of a
## worn id are shown and tinted (variant out of range: the first colour),
## those of other wearable ids hidden; a base-outfit mesh on a segment a
## worn garment covers is hidden, and so is the skin under every shown
## garment.
func set_worn(worn: Dictionary) -> void:
	_worn = worn.duplicate()
	_apply_worn()


func _apply_worn() -> void:
	var covered := {}
	for i in _meshes.size():
		var n := String(_meshes[i].name)
		for id: String in _garment_colours:
			if not n.begins_with(id + "_"):
				continue
			_meshes[i].visible = _worn.has(id)
			if _worn.has(id):
				covered[n.substr(id.length() + 1)] = true
				var list: Array = _garment_colours[id]
				var v := int(_worn[id])
				var tint := Color.from_string(
					String(list[v if v >= 0 and v < list.size() else 0]), Color.WHITE
				)
				for mat: ShaderMaterial in _materials[i]:
					mat.set_shader_parameter("albedo", tint)
	for m in _meshes:
		var n := String(m.name)
		for g: String in _outfit_ids:
			if n.begins_with(g + "_"):
				m.visible = not covered.has(n.substr(g.length() + 1))
	_hide_covered_skin(_outfit_ids + _garment_colours.keys())


## Skin segments under a visible garment mesh <garment>_<segment> are hidden
## (11 §4: nothing clips).
func _hide_covered_skin(garments: Array) -> void:
	var visible_parts := {}
	for m in _meshes:
		for g: String in garments:
			if m.visible and String(m.name).begins_with(g + "_"):
				visible_parts[String(m.name).substr(g.length() + 1)] = true
	for m in _meshes:
		var n := String(m.name)
		if n.begins_with(SKIN_PREFIX):
			m.visible = not visible_parts.has(n.substr(SKIN_PREFIX.length()))


## Uses the "body_fx" tuning group (Q-181); false when keys are missing,
## and then the body shows no feedback.
func configure_feedback(cfg: Dictionary) -> bool:
	for key in FEEDBACK_KEYS:
		if not cfg.has(key):
			return false
	_feedback = cfg
	_configure_shiver()
	return true


func _configure_shiver() -> void:
	if shiver != null and not _feedback.is_empty():
		shiver.max_deg = float(_feedback.shiver_deg)
		shiver.hz = float(_feedback.shiver_hz)


## How cold `warmth` is: 0 at cold_below and above, 1 at 0.
static func cold_of(warmth: float, cfg: Dictionary) -> float:
	var below := float(cfg.cold_below)
	if warmth >= below or below <= 0.0:
		return 0.0
	return clampf((below - warmth) / below, 0.0, 1.0)


## Hand flush at `warmth`: 0 at cold_below and above, flush_max at 0.
static func flush_of(warmth: float, cfg: Dictionary) -> float:
	return float(cfg.flush_max) * cold_of(warmth, cfg)


## Wet sheen at `wetness`: 0 at wet_above and below, 1 when soaked.
static func wet_of(wetness: float, cfg: Dictionary) -> float:
	var above := float(cfg.wet_above)
	if wetness <= above or above >= 1.0:
		return 0.0
	return clampf((wetness - above) / (1.0 - above), 0.0, 1.0)


## Shows the body feedback for `v` (10 §2 rule 9): the hands redden in the
## cold and the arms shiver, skin and clothes look wet. Materials are
## touched only when an amount changes.
func show_vitals(v: Vitals) -> void:
	if _feedback.is_empty():
		return
	if shiver != null:
		shiver.amount = cold_of(v.warmth, _feedback)
	var f := flush_of(v.warmth, _feedback)
	if absf(f - _flush) >= 0.005:
		_flush = f
		var rgb: Array = _feedback.flush_colour
		var colour := Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
		for mat in hand_materials():
			mat.set_shader_parameter("flush", f)
			mat.set_shader_parameter("flush_colour", colour)
	var w := wet_of(v.wetness, _feedback)
	if absf(w - _wet) >= 0.005:
		_wet = w
		for list: Array in _materials:
			for mat: ShaderMaterial in list:
				mat.set_shader_parameter("wet", w)
				mat.set_shader_parameter("wet_roughness", float(_feedback.wet_roughness))


## The hand skin's materials.
func hand_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for i in _meshes.size():
		if String(_meshes[i].name) == HANDS_MESH:
			out.append_array(_materials[i])
	return out


## Bit mask of the layer only the player's own camera lacks.
static func view_mark_mask() -> int:
	return 1 << (VIEW_MARK_LAYER - 1)


## Whether the player's own camera draws the mesh called `mesh_name`.
func in_first_person(mesh_name: String) -> bool:
	for seg: String in _cfg.first_person_segments:
		if mesh_name.ends_with("_" + seg):
			return true
	return false


func _process(_delta: float) -> void:
	if motor != null:
		update_body()


func _physics_process(_delta: float) -> void:
	if motor != null and _cast_query != null:
		update_retract()


## Sweeps the wall cast from the chest along the view's yaw (physics state,
## so call it in a physics tick) and sets `arm_retract`.
func update_retract() -> void:
	var chest := Vector3(0.0, 1.0, 0.0)
	if _chest_bone >= 0:
		chest = local_transform(skeleton) * skeleton.get_bone_global_pose(_chest_bone).origin
	var start := motor.global_position + _turn() * chest
	var forward := Basis(Vector3.UP, view.yaw) * Vector3.FORWARD
	_cast_query.transform = Transform3D(Basis.IDENTITY, start)
	_cast_query.motion = forward * _cast_m
	var space := get_world_3d().direct_space_state
	var hit := space.cast_motion(_cast_query)
	var free := 1.0 if hit.is_empty() else float(hit[0])
	if free >= 1.0:
		# A sphere that starts inside a wall is not reported by the sweep.
		_cast_query.motion = Vector3.ZERO
		if not space.intersect_shape(_cast_query, 1).is_empty():
			free = 0.0
	arm_retract = clampf(1.0 - free, 0.0, 1.0)
	if animator != null:
		animator.arm_retract = arm_retract


## Places the rig for this rendered frame, passes on the view pitch and
## sets every mesh's camera-relative matrix.
func update_body() -> void:
	global_transform = Transform3D(_turn(), motor.get_global_transform_interpolated().origin)
	spine.pitch = view.pitch
	spine.head_turn = -turn_offset
	hold_arm.amount = animator.hold_amount * (1.0 - arm_retract)
	var swing: Vector2 = swing_motion.call() if swing_motion.is_valid() else Vector2.ZERO
	var move := _swing_draw * swing.x + _swing_strike * minf(swing.y, FIST_FOLLOW)
	hold_arm.pitch = view.pitch * (1.0 - spine.share) + move.w
	var on_ground := motor.state != PlayerMotor.State.AIRBORNE
	_swayed = sway.advance(
		get_process_delta_time(), view.yaw, view.pitch, motor.velocity, on_ground
	)
	hold_arm.target = _view_to_skeleton(
		_hold_point + Vector3(move.x, move.y, move.z) + _swayed.origin
	)
	hold_arm.lean = _lean()
	support_arm.lean = hold_arm.lean
	var flat := Vector2(motor.velocity.x, motor.velocity.z).length()
	swim.advance(get_process_delta_time(), motor.is_swimming(), flat)
	_place_hand(hold_arm, hand_view, 1.0)
	support_arm.amount = 0.0
	_place_hand(support_arm, support_view, -1.0)
	var cam_inv := Transform3D(view.global_basis, view.eye_offset).affine_inverse()
	_show_hands(get_process_delta_time())
	var body := Transform3D(_turn(), Vector3.ZERO)
	for i in _meshes.size():
		var vl := Projection(cam_inv * body * local_transform(_meshes[i]))
		for mat: ShaderMaterial in _materials[i]:
			mat.set_shader_parameter("view_local", vl)


func _show_hands(delta: float) -> void:
	var want: Vector2 = hands_in_use.call() if hands_in_use.is_valid() else Vector2.ONE
	if swim.amount > 0.0:
		want = Vector2.ONE
	if _shown == want:
		return
	var step := delta / SHOW_S
	_shown.x = move_toward(_shown.x, want.x, step)
	_shown.y = move_toward(_shown.y, want.y, step)
	for own in _materials:
		for mat: ShaderMaterial in own:
			mat.set_shader_parameter("hands_shown", _shown)
	hands_shown.emit(_shown)


## Sends `arm` to the place in the view that `place_in_view` returns (null:
## left as it is; false: the hand is free and hangs down). A swing tool stays
## in the view near a wall: it is drawn in front of it. In deep water both hands
## swim; `side`: 1 the right one, -1 the left one.
func _place_hand(arm: HoldArm, place_in_view: Callable, side: float) -> void:
	var placed: Variant = place_in_view.call() if place_in_view.is_valid() else null
	var share := animator.hold_amount
	if swim.amount > 0.0:
		placed = swim.hand(side)
		share = smoothstep(0.0, 1.0, swim.amount)
	arm.turn_set = placed is Transform3D
	if not arm.turn_set:
		if placed is bool:
			arm.amount = 0.0
		return
	var hand := _swayed * (placed as Transform3D)
	arm.amount = share
	arm.target = _view_to_skeleton(hand.origin)
	var rig_turn := (_turn() * local_transform(skeleton).basis).orthonormalized()
	arm.turn = (rig_turn.inverse() * view.global_basis * hand.basis).get_rotation_quaternion()


## [right, up, back in metres, turn up in degrees] as a Vector4 in radians.
static func _view_move(v: Array) -> Vector4:
	return Vector4(float(v[0]), float(v[1]), float(v[2]), deg_to_rad(float(v[3])))


## `point` (metres in the view: right, up, back) in skeleton space, from
## local transforms only.
func _view_to_skeleton(point: Vector3) -> Vector3:
	var rig_at := Transform3D(_turn(), Vector3.ZERO) * local_transform(skeleton)
	return rig_at.affine_inverse() * (view.global_basis * point + view.eye_offset)


## The turn about the eye, in skeleton space, that takes the shoulders along
## with the part of the view pitch that the chest leaves over.
func _lean() -> Transform3D:
	var eye := _view_to_skeleton(Vector3.ZERO)
	var side := (_view_to_skeleton(Vector3.RIGHT) - eye).normalized()
	var by := Basis(side, view.pitch * (1.0 - spine.share))
	return Transform3D(by, eye - by * eye)


## The head bone's origin as an offset from the motor's interpolated
## position, for this frame's yaw (the camera runs first and must not read
## last frame's placement), from local transforms only.
func head_offset() -> Vector3:
	var head := skeleton.get_bone_global_pose(_head_bone).origin
	return _turn() * (local_transform(skeleton) * head)


## `node`'s transform relative to this body root, multiplied from local
## transforms (no global position enters it).
func local_transform(node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != self and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Rig yaw: the view's yaw (the bodies face +Z, yaw 0 faces -Z).
func _turn() -> Basis:
	return Basis(Vector3.UP, view.yaw + PI + turn_offset)


func _collect_meshes() -> void:
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh != null:
			_meshes.append(mesh)
			_materials.append(_body_materials(mesh))


## Puts a smooth head of the same size in place of the head meshes, which
## get no render layer, so no camera or light draws them.
func _add_dummy_head() -> void:
	var box := AABB()
	for m in _meshes:
		var n := String(m.name)
		if n == HEAD_MESH:
			box = m.get_aabb()
		if n == HEAD_MESH or n == EYES_MESH or "hair_" in n:
			m.layers = 0
	var holder := BoneAttachment3D.new()
	skeleton.add_child(holder)
	holder.bone_name = "Head"
	var head := MeshInstance3D.new()
	head.name = DUMMY_HEAD
	head.mesh = SphereMesh.new()  # 1 m across, scaled to the head's box
	head.transform = (
		skeleton.get_bone_global_rest(_head_bone).affine_inverse()
		* Transform3D(Basis.from_scale(box.size), box.get_center())
	)
	holder.add_child(head)
	_meshes.append(head)
	_materials.append(_body_materials(head))


## Swaps each surface's material for the body shader with the same colour,
## texture and roughness; garments and imported double-sided materials draw
## both faces.
func _body_materials(mesh: MeshInstance3D) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	var garment := not String(mesh.name).begins_with(SKIN_PREFIX)
	for s in mesh.mesh.get_surface_count():
		var src := mesh.get_active_material(s) as BaseMaterial3D
		var both := garment or (src != null and src.cull_mode == BaseMaterial3D.CULL_DISABLED)
		var mat := ShaderMaterial.new()
		mat.shader = BODY_DOUBLE_SHADER if both else BODY_SHADER
		mat.set_shader_parameter("hidden_first_person", not in_first_person(mesh.name))
		mat.set_shader_parameter("hands_shown", _shown)
		mat.set_shader_parameter("view_depth", ItemLook.VIEW_DEPTH)
		mat.set_shader_parameter(
			"mirror_colour", Color.from_string(String(_cfg.dummy_colour), Color.TRANSPARENT)
		)
		if src != null:
			mat.set_shader_parameter("albedo", src.albedo_color)
			mat.set_shader_parameter("roughness", src.roughness)
			if src.albedo_texture != null:
				mat.set_shader_parameter("albedo_texture", src.albedo_texture)
		mesh.set_surface_override_material(s, mat)
		out.append(mat)
	return out
