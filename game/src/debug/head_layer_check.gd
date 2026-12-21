extends Node3D
## T-10-5 (10 §2 rule 4): the first-person camera draws only the segments it
## should, while the sun's shadow holds the whole body, head included. The
## player body (PlayerBody on the given body scene and clip library) stands
## on a lit plane; the surfaces it must leave out draw their debug face
## colour (front green, back red, unlit). 20 view poses (5 yaws x 4 pitches,
## alternately standing and crouched) must show neither colour; a control
## pose with those surfaces switched on must show some (so the check can
## fail). Then, with the animation frozen, the ground shadow must change when
## the head alone and when all hidden parts are removed; two frames of the
## same pose must not differ (else the animation, not the shadow, was seen).
## Last, the whole shadow must equal the one the meshes throw with a plain
## material (the shader must not use its camera matrix in shadow passes).
## Needs a display:
##   tools/godot.sh res://scenes/debug/head_layer_check.tscn -- \
##       --body <res:// body scene> --clips <res:// clip library> [--frames <dir>]
## Prints one line per pose, then RESULT PASS or FAIL (exit 0 or 1).

const YAWS_DEG: Array[float] = [0.0, 72.0, 144.0, 216.0, 288.0]
const PITCHES_DEG: Array[float] = [-80.0, -40.0, 0.0, 60.0]
const SETTLE_FRAMES := 4
## Fewest ground pixels the shadow must lose without the head, and without
## all hidden parts.
const MIN_HEAD_PIXELS := 100
const MIN_BODY_PIXELS := 2000

var _frames_dir := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("head layer check: needs a display (run without --headless)")
		get_tree().quit(3)
		return
	var args := PlayerCheckRig.args()
	_frames_dir = String(args.get("frames", ""))
	var rig := PlayerCheckRig.new()
	add_child(rig)
	if not rig.build(args):
		print("setup failed: %s" % ", ".join(rig.errors))
		get_tree().quit(2)
		return
	var cam := rig.cam
	var hidden := _hidden_meshes(rig.body)
	_set_all(hidden, "debug_faces", true)
	var failed := hidden.is_empty()
	print("meshes left out: %d" % hidden.size())
	var pose := 0
	for yaw in YAWS_DEG:
		for pitch in PITCHES_DEG:
			rig.motor.crouched = pose % 2 == 1
			cam.yaw = deg_to_rad(yaw)
			cam.pitch = deg_to_rad(pitch)
			var n := _coloured(await rig.shot("pose_%02d" % pose, _frames_dir))
			print(
				(
					"pose %02d yaw %3d pitch %3d %s: %d coloured"
					% [pose, yaw, pitch, "crouch" if rig.motor.crouched else "stand", n]
				)
			)
			failed = failed or n > 0
			pose += 1
	rig.motor.crouched = false
	cam.pitch = deg_to_rad(-80.0)
	_set_all(hidden, "hidden_first_person", false)
	var control := _coloured(await rig.shot("control", _frames_dir))
	print("control (hidden parts switched on): %d coloured" % control)
	failed = failed or control == 0
	_set_all(hidden, "hidden_first_person", true)
	_set_all(hidden, "debug_faces", false)
	cam.yaw = 0.0
	cam.pitch = deg_to_rad(-25.0)
	rig.body.animator.active = false
	var whole := await rig.shot("shadow_whole", _frames_dir)
	var noise := _changed(whole, await rig.shot("shadow_again", _frames_dir))
	for m in hidden:
		if m.name == "skin_head" or m.name == "eyes" or "hair_" in m.name:
			m.visible = false
	var head := _changed(whole, await rig.shot("shadow_no_head", _frames_dir))
	for m in hidden:
		m.visible = false
	var all := _changed(whole, await rig.shot("shadow_without", _frames_dir))
	print(
		(
			(
				"shadow pixels changed: %d same pose (need 0), %d without the head (need >= %d), "
				% [noise, head, MIN_HEAD_PIXELS]
			)
			+ "%d without the hidden parts (need >= %d)" % [all, MIN_BODY_PIXELS]
		)
	)
	failed = failed or noise > 0 or head < MIN_HEAD_PIXELS or all < MIN_BODY_PIXELS
	for m in hidden:
		m.visible = true
	for m: MeshInstance3D in rig.body.rig.find_children("*", "MeshInstance3D", true, false):
		m.material_override = StandardMaterial3D.new()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var wrong := _changed(whole, await rig.shot("shadow_plain", _frames_dir))
	print("shadow pixels unlike a plain material's: %d (need 0)" % wrong)
	failed = failed or wrong > 0
	print("RESULT %s" % ("FAIL" if failed else "PASS"))
	get_tree().quit(1 if failed else 0)


func _hidden_meshes(body: PlayerBody) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in body.rig.find_children("*", "MeshInstance3D", true, false):
		if not body.in_first_person(n.name):
			out.append(n as MeshInstance3D)
	return out


static func _set_all(meshes: Array[MeshInstance3D], key: String, on: bool) -> void:
	for m in meshes:
		for s in m.mesh.get_surface_count():
			(m.get_surface_override_material(s) as ShaderMaterial).set_shader_parameter(key, on)


static func _coloured(img: Image) -> int:
	return PlayerCheckRig.count(
		img,
		func(c: Color) -> bool:
			return (c.g > 0.5 and c.r < 0.2 or c.r > 0.5 and c.g < 0.2) and c.b < 0.2
	)


static func _changed(a: Image, b: Image) -> int:
	var n := 0
	for y in a.get_height():
		for x in a.get_width():
			var d := a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.1:
				n += 1
	return n
