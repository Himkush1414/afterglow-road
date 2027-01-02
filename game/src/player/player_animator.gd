class_name PlayerAnimator
extends AnimationTree
## Whole-body locomotion of the player rig (10 §5, layer 1): a state machine
## of stand and crouch blend spaces (sideways speed x, forward speed y, in
## m/s, with the clips placed at the motor's own gait speeds from the
## "movement" tuning group), the jump one-shots (start, air, land) and the
## mantle one-shot, stretched to the motor's mantle time, a swim blend by
## horizontal speed (swim idle at 0, swim forward at the swim speed), and
## shoulder / front carry blends (carry idle at 0, carry walk at the walk
## speed) while the motor carries. Each frame it
## reads the motor's velocity in the view's frame, its stance and its state;
## the motor's jumped, landed and mantle_started signals start the one-shots.
## Over it, the upper-body layer (10 §5, layer 2: UPPER_ROOT and every bone
## below it) shows the hold pose of the held item (`hold_pose`), except while
## swimming, mantling or carrying, and blends toward the held-close pose by
## `arm_retract` (10 §2 rule 6, set by PlayerBody from its wall cast).
## Clip names: the player clip library's (idle, walk_f, walk_b, walk_l, ...).

const STAND := &"stand"
const CROUCH := &"crouch"
const JUMP_START := &"jump_start"
const AIR := &"air"
const JUMP_LAND := &"jump_land"
const MANTLE := &"mantle"
const SWIM := &"swim"
const CARRY_SHOULDER := &"carry_shoulder"
const CARRY_FRONT := &"carry_front"
const LOCOMOTION := &"locomotion"
const RETRACT := &"retract"
const HOLD := &"hold"
const HOLD_CLIP := &"hold_clip"
## Held poses with a clip (hold_<pose>); carried loads have their own states.
const HOLD_POSES: Array[String] = ["small_1h", "tool_1h", "tool_2h", "torch", "container"]
## Hold clip of the poses without one (things carried in both arms).
const HOLD_ELSE := "tool_2h"
const HELD_CLOSE := "hold_held_close"
## First bone of the upper-body layer: the second spine bone (`spine_02`).
const UPPER_ROOT := "Chest"
const PACE_SHARE := 0.6
const KEYS: Array[String] = [
	"walk_ms",
	"jog_ms",
	"sprint_ms",
	"crouch_ms",
	"back_mult",
	"strafe_mult",
	"anim_blend_s",
	"mantle_s",
	"swim_ms",
]

var errors: PackedStringArray = []
var motor: PlayerMotor
## 0 .. 1: how far the upper body blends toward the held-close pose.
var arm_retract := 0.0
## The held item's held_pose, or "" with empty hands.
var hold_pose := ""
## 0 .. 1: how far the hold pose is blended in.
var hold_amount := 0.0

var _blend_s := 0.0
var _playback: AnimationNodeStateMachinePlayback
var _jumping := false
var _landing := false
var _mantling := false


## Animates the rig under `rig_root` (holding %GeneralSkeleton) with the
## clips of `library`, following `body`; false with `errors`.
func setup(body: PlayerMotor, library: AnimationLibrary, rig_root: Node, cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("movement: missing %s" % key)
	for clip: String in clip_names():
		if library == null or not library.has_animation(clip):
			errors.append("clip library: missing %s" % clip)
	if not errors.is_empty():
		return false
	if motor != null and motor != body:
		motor.jumped.disconnect(_on_jumped)
		motor.landed.disconnect(_on_landed)
		motor.mantle_started.disconnect(_on_mantle_started)
	motor = body
	_blend_s = float(cfg.anim_blend_s)
	if has_animation_library(""):
		remove_animation_library("")
	add_animation_library("", library)
	var skeletons := rig_root.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		errors.append("rig: no skeleton")
		return false
	root_node = get_path_to(rig_root)
	tree_root = _build_tree(cfg, skeletons[0] as Skeleton3D)
	active = true
	_playback = get("parameters/%s/playback" % LOCOMOTION)
	_playback.start(STAND)
	if not motor.jumped.is_connected(_on_jumped):
		motor.jumped.connect(_on_jumped)
	if not motor.landed.is_connected(_on_landed):
		motor.landed.connect(_on_landed)
	if not motor.mantle_started.is_connected(_on_mantle_started):
		motor.mantle_started.connect(_on_mantle_started)
	return true


func _on_jumped() -> void:
	_jumping = true


func _on_landed(_impact_ms: float, _damage_hp: float) -> void:
	_landing = true


func _on_mantle_started(_rise_m: float) -> void:
	_mantling = true


func _process(delta: float) -> void:
	if motor != null and callback_mode_process != ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
		update_state(delta)


## Sets the blend positions and travels the state machine from the motor;
## `delta`: seconds since the last call, for the hold pose's blend.
func update_state(delta := 0.0) -> void:
	_update_hold(delta)
	var v := motor.velocity.rotated(Vector3.UP, -motor.yaw)
	var blend := Vector2(v.x, -v.z)  # x: right of the view, y: forward
	set("parameters/%s/%s/blend_position" % [LOCOMOTION, STAND], blend)
	set("parameters/%s/%s/blend_position" % [LOCOMOTION, CROUCH], blend)
	set("parameters/%s/%s/blend_position" % [LOCOMOTION, SWIM], blend.length())
	for carry: StringName in [CARRY_SHOULDER, CARRY_FRONT]:
		set("parameters/%s/%s/blend_position" % [LOCOMOTION, carry], blend.length())
	set("parameters/%s/blend_amount" % RETRACT, clampf(arm_retract, 0.0, 1.0))
	var ground := CROUCH if motor.crouched else STAND
	if motor.carry_mode == PlayerMotor.Carry.SHOULDER:
		ground = CARRY_SHOULDER
	elif motor.carry_mode == PlayerMotor.Carry.FRONT:
		ground = CARRY_FRONT
	var current := _playback.get_current_node()
	if motor.state == PlayerMotor.State.SWIMMING:
		_jumping = false
		_landing = false
		_mantling = false
		if current != SWIM:
			_playback.travel(SWIM)
	elif _mantling:
		_mantling = false
		_jumping = false
		_landing = false
		_playback.travel(MANTLE)
	elif current == MANTLE or motor.state == PlayerMotor.State.MANTLING:
		pass  # the mantle clip runs to its end, then returns to stand by itself
	elif _jumping:
		_jumping = false
		_playback.travel(JUMP_START)
	elif _landing:
		_landing = false
		if current == AIR or current == JUMP_START:
			_playback.travel(JUMP_LAND)
	elif motor.state == PlayerMotor.State.AIRBORNE and current != JUMP_START:
		if current != AIR:
			_playback.travel(AIR)
	elif motor.state != PlayerMotor.State.AIRBORNE and current != JUMP_LAND and current != ground:
		_playback.travel(ground)


func _update_hold(delta: float) -> void:
	var busy := motor.state in [PlayerMotor.State.SWIMMING, PlayerMotor.State.MANTLING]
	var on := hold_pose != "" and not busy and motor.carry_mode == PlayerMotor.Carry.NONE
	if on:
		var clip := (tree_root as AnimationNodeBlendTree).get_node(HOLD_CLIP)
		(clip as AnimationNodeAnimation).animation = (
			"hold_" + (hold_pose if hold_pose in HOLD_POSES else HOLD_ELSE)
		)
	hold_amount = move_toward(hold_amount, 1.0 if on else 0.0, delta / _blend_s)
	set("parameters/%s/blend_amount" % HOLD, hold_amount)


## The state now played (for checks and the debug overlay).
func current_state() -> StringName:
	return _playback.get_current_node() if _playback else &""


## Every clip the animator plays.
static func clip_names() -> Array[String]:
	var out: Array[String] = [
		"idle",
		"sprint",
		"crouch_idle",
		"jump_start",
		"jump_air",
		"jump_land",
		"mantle",
		"swim_idle",
		"swim_forward",
		HELD_CLOSE,
		"carry_shoulder_idle",
		"carry_shoulder_walk",
		"carry_front_idle",
		"carry_front_walk",
	]
	for d: String in ["f", "b", "l", "r"]:
		out.append_array(["walk_" + d, "jog_" + d, "crouch_walk_" + d])
	for pose in HOLD_POSES:
		out.append("hold_" + pose)
	return out


## Locomotion, then the upper-body blends to the hold pose and toward the
## held-close pose, filtered to UPPER_ROOT and the bones below it in `skel`.
func _build_tree(cfg: Dictionary, skel: Skeleton3D) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node(LOCOMOTION, _build(cfg))
	tree.add_node(&"held_close", _clip(HELD_CLOSE))
	tree.add_node(HOLD_CLIP, _clip("hold_" + HOLD_POSES[0]))
	for blend: StringName in [HOLD, RETRACT]:
		var node := AnimationNodeBlend2.new()
		node.filter_enabled = true
		for bone in upper_bones(skel):
			node.set_filter_path(NodePath("%GeneralSkeleton:" + bone), true)
		tree.add_node(blend, node)
	tree.connect_node(HOLD, 0, LOCOMOTION)
	tree.connect_node(HOLD, 1, HOLD_CLIP)
	tree.connect_node(RETRACT, 0, HOLD)
	tree.connect_node(RETRACT, 1, &"held_close")
	tree.connect_node(&"output", 0, RETRACT)
	return tree


## Names of UPPER_ROOT and every bone below it in `skel`.
static func upper_bones(skel: Skeleton3D) -> PackedStringArray:
	var out := PackedStringArray()
	var root := skel.find_bone(UPPER_ROOT)
	for b in skel.get_bone_count():
		var p := b
		while p >= 0 and p != root:
			p = skel.get_bone_parent(p)
		if root >= 0 and p == root:
			out.append(skel.get_bone_name(b))
	return out


func _build(cfg: Dictionary) -> AnimationNodeStateMachine:
	var walk := float(cfg.walk_ms)
	var jog := float(cfg.jog_ms)
	var back := float(cfg.back_mult)
	var side := float(cfg.strafe_mult)
	var crouch := float(cfg.crouch_ms)
	var stand := _space(
		{
			"idle": Vector2.ZERO,
			"walk_f": Vector2(0, walk),
			"jog_f": Vector2(0, jog),
			"sprint": Vector2(0, float(cfg.sprint_ms)),
			"walk_b": Vector2(0, -walk * back),
			"jog_b": Vector2(0, -jog * back),
			"walk_l": Vector2(-walk * side, 0),
			"jog_l": Vector2(-jog * side, 0),
			"walk_r": Vector2(walk * side, 0),
			"jog_r": Vector2(jog * side, 0),
		},
		_made(cfg)
	)
	var low := _space(
		{
			"crouch_idle": Vector2.ZERO,
			"crouch_walk_f": Vector2(0, crouch),
			"crouch_walk_b": Vector2(0, -crouch * back),
			"crouch_walk_l": Vector2(-crouch * side, 0),
			"crouch_walk_r": Vector2(crouch * side, 0),
		},
		_made(cfg)
	)
	var sm := AnimationNodeStateMachine.new()
	sm.add_node(STAND, stand)
	sm.add_node(CROUCH, low)
	sm.add_node(JUMP_START, _clip("jump_start"))
	sm.add_node(AIR, _clip("jump_air"))
	sm.add_node(JUMP_LAND, _clip("jump_land"))
	var mantle := _clip("mantle")
	mantle.use_custom_timeline = true
	mantle.timeline_length = float(cfg.mantle_s)
	mantle.stretch_time_scale = true
	sm.add_node(MANTLE, mantle)
	var swim := AnimationNodeBlendSpace1D.new()
	swim.min_space = 0.0
	swim.max_space = float(cfg.swim_ms)
	swim.add_blend_point(_clip("swim_idle"), 0.0, -1, &"swim_idle")
	swim.add_blend_point(_clip("swim_forward"), float(cfg.swim_ms), -1, &"swim_forward")
	sm.add_node(SWIM, swim)
	for carry: StringName in [CARRY_SHOULDER, CARRY_FRONT]:
		var space := AnimationNodeBlendSpace1D.new()
		space.min_space = 0.0
		space.max_space = walk
		var idle_clip := String(carry) + "_idle"
		var walk_clip := String(carry) + "_walk"
		space.add_blend_point(_clip(idle_clip), 0.0, -1, StringName(idle_clip))
		space.add_blend_point(_clip(walk_clip), walk, -1, StringName(walk_clip))
		sm.add_node(carry, space)
	var blend := float(cfg.anim_blend_s)
	for pair: Array in [
		[STAND, CROUCH],
		[CROUCH, STAND],
		[STAND, JUMP_START],
		[CROUCH, JUMP_START],
		[STAND, AIR],
		[CROUCH, AIR],
		[JUMP_START, JUMP_LAND],
		[AIR, JUMP_LAND],
		[JUMP_LAND, CROUCH],
		[STAND, MANTLE],
		[CROUCH, MANTLE],
		[JUMP_START, MANTLE],
		[AIR, MANTLE],
		[STAND, SWIM],
		[CROUCH, SWIM],
		[JUMP_START, SWIM],
		[AIR, SWIM],
		[JUMP_LAND, SWIM],
		[MANTLE, SWIM],
		[SWIM, STAND],
		[SWIM, CROUCH],
		[STAND, CARRY_SHOULDER],
		[CARRY_SHOULDER, STAND],
		[STAND, CARRY_FRONT],
		[CARRY_FRONT, STAND],
		[CROUCH, CARRY_SHOULDER],
		[CARRY_SHOULDER, CROUCH],
		[CROUCH, CARRY_FRONT],
		[CARRY_FRONT, CROUCH],
		[CARRY_SHOULDER, CARRY_FRONT],
		[CARRY_FRONT, CARRY_SHOULDER],
		[CARRY_SHOULDER, JUMP_START],
		[CARRY_SHOULDER, AIR],
		[CARRY_FRONT, AIR],
		[CARRY_SHOULDER, SWIM],
		[CARRY_FRONT, SWIM],
		[SWIM, CARRY_SHOULDER],
		[SWIM, CARRY_FRONT],
	]:
		sm.add_transition(pair[0], pair[1], _transition(blend, false))
	sm.add_transition(JUMP_START, AIR, _transition(blend, true))
	sm.add_transition(JUMP_LAND, STAND, _transition(blend, true))
	sm.add_transition(MANTLE, STAND, _transition(blend, true))
	return sm


## Clip -> the speed it was made for, from "clip_ms" of the movement tuning
## (walk, jog, sprint, crouch).
static func _made(cfg: Dictionary) -> Dictionary:
	var ms: Dictionary = cfg.get("clip_ms", {})
	var back := float(cfg.back_mult)
	var side := float(cfg.strafe_mult)
	var made := {"sprint": float(ms.get("sprint", 0.0))}
	for clip: Array in [["walk", "walk"], ["jog", "jog"], ["crouch", "crouch_walk"]]:
		var speed := float(ms.get(clip[0], 0.0))
		made[clip[1] + "_f"] = speed
		made[clip[1] + "_b"] = speed * back
		made[clip[1] + "_l"] = speed * side
		made[clip[1] + "_r"] = speed * side
	return made


## How much quicker a clip made for `made_ms` plays at `speed`: less than in
## step with the ground, since a faster runner also takes longer steps.
static func pace(speed: float, made_ms: float) -> float:
	return pow(speed / made_ms, PACE_SHARE) if made_ms > 0.0 else 1.0


## `points`: clip -> its place; `made`: clip -> the speed it was made for
## (m/s), where that is known.
func _space(points: Dictionary, made: Dictionary = {}) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	var reach := 0.0
	for p: Vector2 in points.values():
		reach = maxf(reach, maxf(absf(p.x), absf(p.y)))
	space.min_space = Vector2(-reach, -reach)
	space.max_space = Vector2(reach, reach)
	for clip: String in points:
		var node := _clip(clip)
		var at: Vector2 = points[clip]
		var quick := pace(at.length(), float(made.get(clip, 0.0)))
		if not is_equal_approx(quick, 1.0):
			node.use_custom_timeline = true
			node.stretch_time_scale = true
			node.timeline_length = get_animation(clip).length / quick
			node.loop_mode = Animation.LOOP_LINEAR
		space.add_blend_point(node, at, -1, StringName(clip))
	return space


func _clip(name: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = name
	return node


## A transition with cross-fade `blend`; `at_end`: taken by itself when the
## clip ends.
func _transition(blend: float, at_end: bool) -> AnimationNodeStateMachineTransition:
	var t := AnimationNodeStateMachineTransition.new()
	t.xfade_time = blend
	if at_end:
		t.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
		t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	return t
