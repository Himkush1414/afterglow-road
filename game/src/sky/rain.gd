class_name Rain
extends Node3D
## Rain (08 §4.4, §4.5). Exposure of a point is 1 when a ray straight up,
## tilted toward upwind by the local wind speed, hits nothing on the
## blocking layers (buildings, player pieces, tents), else 0; under dense
## forest canopy it is scaled down. The visible rain is a GPU particle
## volume that follows the camera and falls at fall_ms slanted by the wind
## (atan(w / fall_ms)). With collisions (Forward+) a camera-following height
## field stops drops at roofs. Without (Mobile, A-17 fallback: its height
## field is not re-captured after it moves) the volume hides while the
## camera's rain exposure is 0. Splashes rise from a disc on the ground
## under the camera and hide while the camera is sheltered. Below a roof of
## `roofs` (the crown of a very big tree) no drop is drawn at all. All
## numbers come from the "rain" tuning.

const STREAK_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
#include "res://shaders/common/rain_roof.gdshaderinc"
uniform float alpha = 0.3;

void vertex() {
	// Billboard about the particle's own Y axis (aligned to its velocity).
	vec3 axis = MODEL_MATRIX[1].xyz;
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 side = normalize(cross(normalize(axis), CAMERA_POSITION_WORLD - centre));
	vec3 world = centre + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) + axis * VERTEX.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	if (under_roof(centre)) {
		POSITION = vec4(0.0, 0.0, -2.0, 1.0);  // outside the picture
	}
}

void fragment() {
	NORMAL = vec3(0.0, 0.0, 1.0);
	ALBEDO = vec3(0.8, 0.85, 0.9);
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALPHA = alpha * across * smoothstep(0.0, 0.3, UV.y) * smoothstep(1.0, 0.7, UV.y);
}
"""
const SPLASH_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
#include "res://shaders/common/rain_roof.gdshaderinc"
uniform float alpha = 0.6;
uniform float radius_m = 8.0;
varying float near;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	near = 1.0 - smoothstep(radius_m - 1.0, radius_m, distance(CAMERA_POSITION_WORLD, centre));
	near *= under_roof(centre) ? 0.0 : 1.0;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]
	);
}

void fragment() {
	NORMAL = vec3(0.0, 0.0, 1.0);
	ALBEDO = vec3(0.8, 0.85, 0.9);
	float r = length(UV * 2.0 - 1.0);
	ALPHA = alpha * COLOR.a * near * (1.0 - smoothstep(0.4, 1.0, r));
}
"""

const SHEET_SHADER := "res://shaders/rain_sheet.gdshader"
const SHEET_SIDES := 32

var errors: PackedStringArray = []
## Rain intensity 0..1 from the weather.
var intensity := 0.0
## Tilts the up ray; null or unconfigured means no tilt.
var wind: Wind
var world: WorldData
## Tree cover 0..1 at an engine position; defaults to the world's mask.
var canopy_of: Callable
## The particle volume (null until build_volume).
var particles: GPUParticles3D
var height_field: GPUParticlesCollisionHeightField3D
## The rain further off (null: none in the tuning).
var sheets: MeshInstance3D
## Droplets thrown up from a ground disc around the camera.
var splashes: GPUParticles3D
## False when the volume was built without collisions (fallback).
var collides := true
## Ground height under an engine position for fallback splashes; defaults
## to the world's terrain.
var ground_of: Callable
## Crowns that let no rain through: x and z of the middle, radius, height of
## the top (engine metres).
var roofs: Array[Vector4] = []

var _cfg := {}
var _mask := 0
var _pm: ParticleProcessMaterial
var _shelter_wait := 0.0


## Takes the "rain" tuning group. False and `errors` when a blocking layer
## is outside 1..32.
func configure(cfg: Dictionary) -> bool:
	errors.clear()
	_cfg = cfg
	_mask = 0
	for layer: Variant in cfg.block_layers:
		if int(layer) < 1 or int(layer) > 32:
			errors.append("rain: block layer %s outside 1..32" % layer)
		else:
			_mask |= 1 << (int(layer) - 1)
	if (cfg.get("volume_m", [0, 0, 0]) as Array).size() != 3:
		errors.append("rain: volume_m needs 3 sizes")
	if cfg.has("ripple_cell_m"):
		RenderingServer.global_shader_parameter_set("rain_ripple_cell_m", float(cfg.ripple_cell_m))
		RenderingServer.global_shader_parameter_set(
			"rain_ripple_period_s", float(cfg.ripple_period_s)
		)
		RenderingServer.global_shader_parameter_set(
			"rain_ripple_strength", float(cfg.ripple_strength)
		)
	return errors.is_empty()


func is_configured() -> bool:
	return not _cfg.is_empty()


## Takes the weather's blended parameters (rain intensity) and hands the
## intensity to the water shaders (ripples).
func set_from_weather(p: Dictionary) -> void:
	intensity = float(p.rain)
	RenderingServer.global_shader_parameter_set("rain_intensity", intensity)


## Builds the particle volume with `streaks` drops at full intensity (the
## quality preset's rain_streaks); with `collide` also the roof height field
## and the splash drops, else the fallback (see the class note).
func build_volume(streaks: int, collide := true) -> void:
	for n: Node in [particles, height_field, splashes, sheets]:
		if n != null:
			remove_child(n)  # frees the names for the new nodes
			n.queue_free()
	height_field = null
	sheets = null
	if _cfg.has("sheets"):
		sheets = _build_sheets(_cfg.sheets)
		add_child(sheets)
	collides = collide
	var size := _volume()
	_pm = ParticleProcessMaterial.new()
	_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pm.emission_box_extents = Vector3(size.x * 0.5, 0.0, size.z * 0.5)
	_pm.spread = 0.0
	_pm.gravity = Vector3.ZERO
	_pm.particle_flag_align_y = true
	_pm.collision_mode = (
		ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		if collide
		else ParticleProcessMaterial.COLLISION_DISABLED
	)
	particles = GPUParticles3D.new()
	particles.name = "Drops"
	particles.amount = maxi(streaks, 1)
	particles.lifetime = lifetime()
	particles.preprocess = lifetime()
	particles.process_material = _pm
	particles.collision_base_size = float(_cfg.collision_size_m)
	particles.visibility_aabb = AABB(
		Vector3(-size.x, -size.y * 1.5, -size.z), Vector3(size.x * 2.0, size.y * 2.0, size.z * 2.0)
	)
	var streak := QuadMesh.new()
	streak.size = Vector2(float(_cfg.streak_width_m), float(_cfg.streak_length_m))
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = STREAK_SHADER
	mat.set_shader_parameter("alpha", float(_cfg.streak_alpha))
	streak.material = mat
	particles.draw_pass_1 = streak
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	splashes = _build_splashes(streaks)
	add_child(splashes)
	if not collide:
		follow(Vector3.ZERO)
		return
	height_field = GPUParticlesCollisionHeightField3D.new()
	var hf := float(_cfg.height_field_m)
	height_field.size = Vector3(hf, hf, hf)
	height_field.resolution = (
		_resolution(int(_cfg.height_field_res)) as GPUParticlesCollisionHeightField3D.Resolution
	)
	height_field.follow_camera_enabled = true
	height_field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_ALWAYS
	add_child(height_field)
	follow(Vector3.ZERO)


## Seconds a drop takes to fall through the volume's height.
func lifetime() -> float:
	return _volume().y / float(_cfg.fall_ms)


## Drop velocity at `eye`: fall_ms down plus the wind's speed downwind, so
## the streak slant is atan(w / fall_ms).
func fall_velocity(eye: Vector3) -> Vector3:
	var v := Vector3(0.0, -float(_cfg.fall_ms), 0.0)
	if wind != null and wind.is_configured():
		v += Vector3(wind.dir.x, 0.0, wind.dir.y) * wind.speed_at(eye)
	return v


## Moves the volume to `eye` (its top above, shifted upwind so the slanted
## drops fill the box around the eye) and applies the wind and intensity.
## The Rain node itself stays at the origin.
func follow(eye: Vector3) -> void:
	if particles == null:
		return
	var v := fall_velocity(eye)
	var drift := Vector3(v.x, 0.0, v.z) * lifetime() * 0.5
	particles.position = eye + Vector3(0.0, _volume().y * 0.5, 0.0) - drift
	_pm.direction = v.normalized()
	_pm.initial_velocity_min = v.length()
	_pm.initial_velocity_max = v.length()
	particles.amount_ratio = clampf(intensity, 0.0, 1.0)
	particles.emitting = intensity > 0.0
	splashes.position = Vector3(eye.x, _ground(eye), eye.z)
	splashes.amount_ratio = particles.amount_ratio
	splashes.emitting = particles.emitting
	if sheets != null:
		sheets.position = eye
		sheets.visible = particles.emitting
		(sheets.material_override as ShaderMaterial).set_shader_parameter(
			"slant", Vector2(v.x, v.z) / float(_cfg.fall_ms)
		)
	if height_field != null:
		# The built-in camera following moves it in x and z only.
		height_field.position.y = eye.y


## The roof whose rim is nearest to `eye`; radius 0 without any.
func roof_near(eye: Vector3) -> Vector4:
	var best := Vector4.ZERO
	var least := INF
	for roof in roofs:
		var gap := Vector2(eye.x - roof.x, eye.z - roof.y).length() - roof.z
		if gap < least:
			least = gap
			best = roof
	return best


## True below one of the `roofs`.
func below_roof(pos: Vector3) -> bool:
	var roof := roof_near(pos)
	return pos.y < roof.w and Vector2(pos.x - roof.x, pos.z - roof.y).length() < roof.z


## Hides the splashes while `eye` is sheltered (rain exposure 0), and the
## volume too without collisions (with them the height field stops drops).
func shelter(eye: Vector3) -> void:
	var open := exposure_at(eye) > 0.0
	particles.visible = collides or open
	splashes.visible = open or below_roof(eye)  # from below a crown one sees them outside


func _process(delta: float) -> void:
	if particles == null or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	follow(cam.global_position)
	_shelter_wait -= delta
	if _shelter_wait <= 0.0:
		_shelter_wait = float(_cfg.shelter_check_s)
		shelter(cam.global_position)
		RenderingServer.global_shader_parameter_set("rain_roof", roof_near(cam.global_position))


func _ground(eye: Vector3) -> float:
	if ground_of.is_valid():
		return float(ground_of.call(eye))
	if world != null and world.is_loaded():
		return world.height_at(eye.x, eye.z)
	return eye.y


func _build_splashes(streaks: int) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 45.0
	pm.initial_velocity_min = float(_cfg.splash_speed_ms) * 0.5
	pm.initial_velocity_max = float(_cfg.splash_speed_ms)
	pm.gravity = Vector3(0.0, -9.8, 0.0)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = float(_cfg.splash_radius_m)
	pm.emission_ring_inner_radius = 0.0
	pm.emission_ring_height = 0.0
	pm.emission_ring_cone_angle = 90.0
	var p := GPUParticles3D.new()
	p.name = "Splashes"
	p.amount = maxi(int(streaks * float(_cfg.splash_share)), 1)
	p.lifetime = float(_cfg.splash_s)
	p.process_material = pm
	var r := float(_cfg.splash_radius_m)
	p.visibility_aabb = AABB(Vector3(-r, -r, -r), Vector3(r, r, r) * 2.0)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * float(_cfg.splash_size_m)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SPLASH_SHADER
	mat.set_shader_parameter("radius_m", r)
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## Rings of falling streaks around the eye: `cfg` {radii_m, alpha, width_m,
## column_m, low, high} (shares of the radius below and above the eye).
func _build_sheets(cfg: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Sheets"
	node.mesh = sheet_mesh(cfg.radii_m, float(cfg.low), float(cfg.high))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = load(SHEET_SHADER)
	for key: String in ["alpha", "width_m", "column_m", "low", "high"]:
		mat.set_shader_parameter(key, float(cfg[key]))
	mat.set_shader_parameter("fall_ms", float(_cfg.fall_ms))
	node.material_override = mat
	return node


static func sheet_mesh(radii: Array, low: float, high: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: float in radii:
		st.set_uv2(Vector2(r, 0.0))
		for i in SHEET_SIDES:
			for k: Vector2 in [
				Vector2(0, 0),
				Vector2(0, 1),
				Vector2(1, 1),
				Vector2(0, 0),
				Vector2(1, 1),
				Vector2(1, 0)
			]:
				var around := (i + k.x) / SHEET_SIDES
				var y := r * lerpf(low, high, k.y)
				st.set_uv(Vector2(around, y))
				st.add_vertex(Vector3(r * cos(around * TAU), y, r * sin(around * TAU)))
	return st.commit()


func _volume() -> Vector3:
	var v: Array = _cfg.volume_m
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


## Height field resolution enum for a side in pixels (256 → 0 … 8192 → 5).
static func _resolution(px: int) -> int:
	var r := 0
	var side := 256
	while side < px and r < 5:
		side *= 2
		r += 1
	return r


## Rain exposure 0..1 at an engine position.
func exposure_at(pos: Vector3) -> float:
	if below_roof(pos) or _roofed(pos):
		return 0.0
	var cover := 0.0
	if canopy_of.is_valid():
		cover = float(canopy_of.call(pos))
	elif world != null and world.is_loaded():
		cover = world.tree_cover_at(pos.x, pos.z)
	return float(_cfg.canopy_factor) if cover > float(_cfg.canopy_cover) else 1.0


## Unit vector of the up ray at `pos`: tilted toward upwind by
## tilt_deg_per_ms per m/s of the local wind.
func ray_direction(pos: Vector3) -> Vector3:
	if wind == null or not wind.is_configured():
		return Vector3.UP
	var tilt := deg_to_rad(float(_cfg.tilt_deg_per_ms) * wind.speed_at(pos))
	var upwind := -Vector3(wind.dir.x, 0.0, wind.dir.y)
	return Vector3.UP * cos(tilt) + upwind * sin(tilt)


func _roofed(pos: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var from := pos + Vector3(0.0, float(_cfg.ray_start_m), 0.0)
	var to := from + ray_direction(pos) * float(_cfg.ray_length_m)
	var q := PhysicsRayQueryParameters3D.create(from, to, _mask)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
