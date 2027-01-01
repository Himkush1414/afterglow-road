class_name StormPeaks
extends Node3D
## Mountains whose weather never clears: dark clouds turn round their tops at
## every hour, lightning strikes among them, and whoever is near enough hears
## the thunder later. A strike never falls near the viewer. The mountains
## stand where the "peak_storms" tuning puts them; one MultiMesh for all
## clouds, one quad for the bolt.

const SHADER := "res://shaders/mist_far.gdshader"
## Share of the night's light on clouds that reaches these.
const NIGHT_LIT := 0.5
## Share of that which they show on the side away from it.
const NIGHT_SHADE := 0.6
## Seconds between two looks at the light of the sky.
const LIGHT_EVERY_S := 1.0

var rng := RandomNumberGenerator.new()
var clouds: MultiMeshInstance3D
var bolt: MeshInstance3D
## Seconds since setup, and the time of the next strike.
var time_s := 0.0
var next_strike_s := 0.0
## Where the last strike hit (engine coordinates).
var struck_at := Vector3.ZERO

var _cfg := {}
## Tops of the mountains (engine coordinates) and how wide their storms are.
var _tops: Array[Vector3] = []
var _reach: PackedFloat32Array = []
var _struck_s := -INF
var _light_s := 0.0
var _sky: SkyDome
var _lightning: Lightning


## Adds the storms to `game` when the content has any; `amount` scales the
## number of clouds (quality).
static func add_to(game: Game, amount: float) -> StormPeaks:
	var cfg := ContentDB.tuning("peak_storms")
	if cfg.is_empty():
		return null
	var s := StormPeaks.new()
	s.name = "StormPeaks"
	s._sky = game.sky_dome
	s._lightning = game.lightning
	s.setup(cfg, game.world.map_to_world, amount)
	game.add_child(s)
	return s


func setup(cfg: Dictionary, map_to_world: Callable, amount: float) -> void:
	_cfg = cfg
	rng.randomize()
	next_strike_s = _interval()
	for p: Dictionary in cfg.places:
		_tops.append(map_to_world.call(Vector3(p.at[0], p.y, p.at[1])))
		_reach.append(float(p.r_m))
	_make_clouds(amount)
	bolt = MeshInstance3D.new()
	bolt.mesh = QuadMesh.new()
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = Lightning.BOLT_SHADER
	bolt.material_override = mat
	bolt.visible = false
	add_child(bolt)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		advance(delta, cam.global_position)
	_light_s -= delta
	if _light_s <= 0.0 and _sky != null and _sky.updates > 0:
		_light_s = LIGHT_EVERY_S
		var lamp: Variant = _sky.material.get_shader_parameter("night_lamp")
		var from: Variant = _sky.material.get_shader_parameter("night_lamp_dir")
		if lamp is Vector3 and from is Vector3:
			light(_sky.shown_values(), lamp as Vector3, from as Vector3)
		else:
			light(_sky.shown_values())
		# Nobody sees them through thick fog.
		clouds.visible = SkyDome.thick_fog(_sky.visibility_m) < 0.5


## Moves `dt` seconds on for a viewer at `eye`.
func advance(dt: float, eye: Vector3) -> void:
	time_s += dt
	if time_s >= next_strike_s:
		next_strike_s = time_s + _interval()
		_strike(eye)
	var shine := glow(time_s - _struck_s)
	bolt.visible = shine > 0.0
	(clouds.material_override as ShaderMaterial).set_shader_parameter("flash", shine)
	if shine > 0.0:
		(bolt.material_override as ShaderMaterial).set_shader_parameter("glow", shine)


## The clouds take the light of the sky, darkened by "dark" and paled by "haze".
## `lamp` from `lamp_dir` is the light of the night on the clouds.
func light(now: Dictionary, lamp := Vector3.ZERO, lamp_dir := Vector3.UP) -> void:
	var day := smoothstep(-0.05, 0.15, (now.sun_dir as Vector3).y)
	var sky: Color = now.horizon
	var m := clouds.material_override as ShaderMaterial
	var tint := Color(String(_cfg.colour))
	# seen through so much air, the darkest cloud takes on some of its colour
	var night := Color(lamp.x, lamp.y, lamp.z) * (1.0 - day) * NIGHT_LIT
	var shade := (sky * tint * float(_cfg.dark)).lerp(sky, float(_cfg.haze))
	m.set_shader_parameter("colour", (shade + night * NIGHT_SHADE).clamp())
	m.set_shader_parameter("sun_colour", (now.sun_colour as Color) * day * float(_cfg.lit) + night)
	m.set_shader_parameter("sun_dir", now.sun_dir if day > 0.3 else lamp_dir)


## Brightness `t` seconds after a strike: two blows of light, then nothing.
func glow(t: float) -> float:
	var length := float(_cfg.flash_s)
	if t < 0.0 or t >= length:
		return 0.0
	return (1.0 - t / length) * (0.45 + 0.55 * absf(cos(t / length * PI * 2.5)))


## Strikes one of the mountains that are not too near to `eye`.
func _strike(eye: Vector3) -> void:
	var fit: Array[int] = []
	for i in _tops.size():
		if Vector2(_tops[i].x - eye.x, _tops[i].z - eye.z).length() - _reach[i] > _cfg.clear_m:
			fit.append(i)
	if fit.is_empty():
		return
	var at := fit[rng.randi() % fit.size()]
	var turn := rng.randf() * TAU
	var off := Vector3(cos(turn), 0.0, sin(turn)) * _reach[at] * rng.randf_range(0.1, 0.8)
	var high := rng.randf_range(float(_cfg.bolt_m[0]), float(_cfg.bolt_m[1]))
	struck_at = _tops[at] + off
	_struck_s = time_s
	var flat := Vector3(struck_at.x - eye.x, 0.0, struck_at.z - eye.z)
	var size := Basis.from_scale(Vector3(high * 1.2, high, 1.0))
	bolt.transform = Transform3D(
		Basis.looking_at(flat) * size, struck_at + Vector3.UP * high * 0.35
	)
	(bolt.material_override as ShaderMaterial).set_shader_parameter("seed", rng.randf() * 100.0)
	var m := clouds.material_override as ShaderMaterial
	m.set_shader_parameter("flash_at", struck_at + Vector3.UP * high * 0.7)
	if _lightning != null and flat.length() < float(_cfg.hear_m):
		_lightning.sound_from(flat.length())


## Where the clouds hang: `each` of them round every top.
func places(each: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var placed := RandomNumberGenerator.new()
	placed.seed = 1
	for top in _tops.size():
		for i in each:
			var turn := i * TAU / each + placed.randf() * 0.6
			var off := _reach[top] * sqrt(placed.randf_range(0.02, 1.0))
			var wide := placed.randf_range(float(_cfg.width_m[0]), float(_cfg.width_m[1]))
			var high := placed.randf_range(float(_cfg.high_m[0]), float(_cfg.high_m[1]))
			var at := _tops[top] + Vector3(cos(turn), 0.0, sin(turn)) * off
			at.y += placed.randf_range(float(_cfg.lift_m[0]), float(_cfg.lift_m[1]))
			out.append(Transform3D(Basis.from_scale(Vector3(wide, high, wide)), at))
	return out


func _make_clouds(amount: float) -> void:
	var where := places(maxi(4, roundi(int(_cfg.clouds) * amount)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = where.size()
	for i in where.size():
		mm.set_instance_transform(i, where[i])
		mm.set_instance_custom_data(i, Color(fmod(i * 0.618, 1.0), 1.0, 0.0, 0.0))
	clouds = MultiMeshInstance3D.new()
	clouds.name = "Clouds"
	clouds.multimesh = mm
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	for key: String in ["density", "drift_m", "period_s", "soft_m", "near_m", "flash_m"]:
		m.set_shader_parameter(key, float(_cfg[key]))
	clouds.material_override = m
	add_child(clouds)


func _interval() -> float:
	return rng.randf_range(float(_cfg.interval_s[0]), float(_cfg.interval_s[1]))
