class_name FireSteam
extends GPUParticles3D
## Steam from rain on one fire (09 §8 "Rain on fire"): soft lit puffs in
## steam_colour (may carry an alpha: #RRGGBBAA) that rise at steam_rise_ms
## and fade. The count is steam_max × the rain load on the fire (0..1), and
## none on a fire that is not lit. The system is sized for steam_max; changes
## only set the shown share (amount_ratio), so it never restarts. The draw
## mesh is shared by all fires. Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = [
	"steam_max", "steam_life_s", "steam_rise_ms", "steam_size_m", "steam_colour"
]

static var _draw: QuadMesh

## Puffs shown now.
var count := 0

var _cfg := {}


## Uses the "fire_fx" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	amount = maxi(1, int(cfg.steam_max))
	lifetime = float(cfg.steam_life_s)
	local_coords = false
	process_material = _process_material(cfg)
	draw_pass_1 = _shared_draw(cfg)
	var rise := float(cfg.steam_rise_ms) * lifetime
	visibility_aabb = AABB(Vector3(-rise, 0.0, -rise), Vector3(2.0 * rise, rise * 1.5, 2.0 * rise))
	show_rain(0.0, false)
	return true


## Shows steam for `rain_load` (0..1) on a fire that is `lit` or not.
func show_rain(rain_load: float, lit: bool) -> void:
	var share := clampf(rain_load, 0.0, 1.0) if lit else 0.0
	count = roundi(float(_cfg.steam_max) * share)
	amount_ratio = clampf(float(count) / amount, 0.0, 1.0)
	emitting = count > 0


static func _process_material(cfg: Dictionary) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = float(cfg.steam_size_m)
	pm.direction = Vector3.UP
	pm.spread = 15.0
	pm.initial_velocity_min = float(cfg.steam_rise_ms) * 0.7
	pm.initial_velocity_max = float(cfg.steam_rise_ms)
	pm.gravity = Vector3.ZERO
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_curve = grow_tex
	var white := Color.from_string(str(cfg.steam_colour), Color.WHITE)
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.1, 1.0])
	fade.colors = PackedColorArray([Color(white, 0.0), white, Color(white, 0.0)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	pm.color_ramp = fade_tex
	return pm


## One soft, lit puff shared by all fires.
static func _shared_draw(cfg: Dictionary) -> QuadMesh:
	if _draw != null:
		return _draw
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.gradient = Gradient.new()
	soft.gradient.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	soft.gradient.colors = PackedColorArray(
		[Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.45), Color(1.0, 1.0, 1.0, 0.0)]
	)
	mat.albedo_texture = soft
	_draw = QuadMesh.new()
	_draw.size = Vector2.ONE * float(cfg.steam_size_m)
	_draw.material = mat
	return _draw
