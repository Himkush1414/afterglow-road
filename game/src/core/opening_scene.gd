class_name OpeningScene
extends Node
## The first moments of a new game: the player lies on the ground and wakes.
## Two heavy blinks, a flash of the sun, birds fly up, the gaze sinks from
## the leaves to the land, then they stand up and can move. A camera of its
## own plays it and hands over to the player's. Jump, confirm or
## a tap ends it early.
## Places: the "opening" tuning group (map metres).

const LIDS := "res://shaders/eyelids.gdshader"
const LENGTH_S := 14.0
const FLASH_S := 4.3
const BIRDS_S := 5.4
const STAND_S := 10.8
const HUD_S := 1.5
## Height of the eyes above the ground while lying.
const LYING_M := 0.34
const BIRDS := 13
const BIRD_SPAN_M := 0.55
## Keys of [seconds, value], joined by smooth steps.
const OPEN := [
	[0.0, 0.0],
	[1.3, 0.0],
	[2.0, 0.24],
	[2.5, 0.0],
	[3.0, 0.0],
	[3.6, 0.5],
	[4.0, 0.04],
	[4.3, 0.04],
	[5.6, 1.0]
]
const BLUR := [[0.0, 1.0], [3.6, 0.8], [4.6, 0.55], [7.4, 0.0]]
const GLOW := [[FLASH_S, 0.0], [FLASH_S + 0.35, 0.95], [FLASH_S + 2.6, 0.0]]
const PITCH_DEG := [[0.0, 58.0], [6.2, 54.0], [9.6, 4.0], [STAND_S, 2.0], [LENGTH_S, -2.0]]
const ROLL_DEG := [[0.0, 13.0], [6.4, 11.0], [10.4, 0.0]]
const TURN := [[6.0, 0.0], [10.2, 1.0]]
const RISE := [[8.4, 0.0], [10.4, 0.28], [STAND_S, 0.3], [13.2, 1.0]]

var _game: Game
var _cfg := {}
var _t := 0.0
var _cam: Camera3D
var _lids: ShaderMaterial
var _birds: MultiMeshInstance3D
var _from_yaw := 0.0
var _to_yaw := 0.0
var _base := Vector3.ZERO
var _seed: Array[Vector4] = []
## Interface part -> its process mode before the scene.
var _modes := {}


## Plays the opening in `game`; nothing without its tuning or a player.
static func play(game: Game) -> OpeningScene:
	var cfg := ContentDB.tuning("opening")
	if cfg.is_empty() or game.player == null:
		return null
	var out := OpeningScene.new()
	out.name = "OpeningScene"
	out._game = game
	out._cfg = cfg
	game.add_child(out)
	return out


## Value at `t` seconds of the keys [[s, value], ...].
static func at(keys: Array, t: float) -> float:
	if t <= float(keys[0][0]):
		return keys[0][1]
	for k in range(1, keys.size()):
		if t < float(keys[k][0]):
			var share := smoothstep(float(keys[k - 1][0]), float(keys[k][0]), t)
			return lerpf(keys[k - 1][1], keys[k][1], share)
	return keys[-1][1]


func _ready() -> void:
	var p := _game.player
	_base = p.motor.global_position
	_base.y = _game.world.height_at(_base.x, _base.z)
	_from_yaw = _yaw_to(_cfg.look_up_at)
	_to_yaw = _yaw_to(_cfg.look_out_to)
	p.reads_input = false
	p.cam.reads_input = false
	p.cam.yaw = _to_yaw
	p.cam.pitch = deg_to_rad(at(PITCH_DEG, LENGTH_S))
	p.body.visible = false
	_cam = Camera3D.new()
	_cam.fov = p.cam.fov
	_cam.near = p.cam.near
	_cam.far = p.cam.far
	_cam.keep_aspect = p.cam.keep_aspect
	_cam.attributes = p.cam.attributes
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_cam)
	_cam.current = true
	var layer := CanvasLayer.new()
	layer.layer = -1  # under the pause menu
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lids = ShaderMaterial.new()
	_lids.shader = load(LIDS)
	rect.material = _lids
	layer.add_child(rect)
	add_child(layer)
	_make_birds()
	_hud(0.0)
	show_at(0.0)


func _process(delta: float) -> void:
	_t += delta
	if _t >= LENGTH_S:
		finish()
	else:
		show_at(_t)


func _input(event: InputEvent) -> void:
	if _t > float(_cfg.get("skip_after_s", 2.0)) and skips(event):
		finish()


## Whether `event` asks to end the opening: jump, confirm, a click or a tap,
## but not the keys one already holds to walk.
static func skips(event: InputEvent) -> bool:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		return event.is_pressed()
	for action: StringName in [&"jump", &"interact", &"ui_accept"]:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			return true
	return false


## Shows the moment `t` seconds after the start.
func show_at(t: float) -> void:
	_t = t
	var eyes := _game.player.cam.eye_height_m()
	var up := lerpf(LYING_M, eyes, at(RISE, t))
	var yaw := lerp_angle(_from_yaw, _to_yaw, at(TURN, t))
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(at(PITCH_DEG, t)))
	turn *= Basis(Vector3.BACK, deg_to_rad(at(ROLL_DEG, t)))
	var view := Transform3D(turn, _base + Vector3.UP * (up + 0.012 * sin(t * 1.5)))
	var over := smoothstep(LENGTH_S - 1.0, LENGTH_S, t)
	_cam.global_transform = view.interpolate_with(_game.player.cam.global_transform, over)
	_lids.set_shader_parameter("open", at(OPEN, t))
	_lids.set_shader_parameter("blur", at(BLUR, t))
	_lids.set_shader_parameter("glow", at(GLOW, t))
	_fly(t - BIRDS_S)


## Hands over to the player.
func finish() -> void:
	set_process(false)
	set_process_input(false)
	var p := _game.player
	if p != null:
		p.cam.current = true
		p.body.visible = true
		p.reads_input = true
		p.cam.reads_input = true
	_hud(1.0)
	queue_free()


## The parts of the interface, except the pause menu, at opacity `alpha`:
## hidden they stand still, since some set their own opacity; they come back
## softly.
func _hud(alpha: float) -> void:
	for part: Node in _game.get_node("UI").get_children():
		if not part is CanvasItem or part.name == &"PauseMenu":
			continue
		if alpha <= 0.0:
			_modes[part] = part.process_mode
			part.process_mode = Node.PROCESS_MODE_DISABLED
			(part as CanvasItem).modulate.a = 0.0
		elif _modes.has(part):
			part.process_mode = _modes[part]
			_game.create_tween().tween_property(part, "modulate:a", alpha, HUD_S)


func _yaw_to(map: Array) -> float:
	var there := _game.world.map_to_world(Vector3(float(map[0]), 0.0, float(map[1])))
	return atan2(_base.x - there.x, _base.z - there.z)


## Birds that rest on the ground towards the view and fly up when the light
## comes.
func _make_birds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = Birds.bird_mesh(BIRD_SPAN_M)
	mm.instance_count = BIRDS
	for i in BIRDS:
		_seed.append(Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf_range(1.6, 2.4), 0.0, 0.0))
	_birds = MultiMeshInstance3D.new()
	_birds.multimesh = mm
	_birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_birds.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var m := ShaderMaterial.new()
	m.shader = load(Birds.SHADER)
	_birds.material_override = m
	add_child(_birds)


## Birds `t` seconds after they flew up; hidden before.
func _fly(t: float) -> void:
	_birds.visible = t > 0.0
	if not _birds.visible:
		return
	var box := AABB(_base, Vector3.ZERO)
	for i in BIRDS:
		var s := _seed[i]
		var own := maxf(t - s.x * 0.8, 0.0)
		var a := _to_yaw + (s.y - 0.5) * 1.1
		var out := Vector3(-sin(a), 0.0, -cos(a))
		var side := Vector3(out.z, 0.0, -out.x)
		var way := out * (9.0 + s.z * 9.0 + own * (3.0 + 2.5 * s.w))
		way += side * sin(own * 0.9 + s.y * 6.0) * 1.6
		way.y = 0.3 + own * (2.3 + 1.5 * s.x) - own * own * 0.06
		var ahead := (out * 3.6 + Vector3.UP * 1.6 + side * cos(own * 0.9 + s.y * 6.0)).normalized()
		var pose := Transform3D(Basis.looking_at(ahead, Vector3.UP), _base + way)
		_birds.multimesh.set_instance_transform(i, pose)
		box = box.expand(pose.origin)
	_birds.custom_aabb = box.grow(1.0)
