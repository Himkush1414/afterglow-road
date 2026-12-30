class_name FireEmbers
extends GPUParticles3D
## Embers rising from one fire (09 §8): GPU particles with turbulence whose
## count follows the heat level (embers_by_level[level], × embers_phone on
## the phone path), pushed sideways by the wind (ember_wind × w_eff m/s²),
## and a one-shot burst when fuel is added. The system is sized for the
## largest count; a level only changes the shown share (amount_ratio), so
## it never restarts. The draw mesh is shared by all fires. Numbers: the
## "fire_fx" tuning group.

const KEYS: Array[String] = [
	"embers_by_level",
	"embers_phone",
	"ember_life_s",
	"ember_rise_ms",
	"ember_size_m",
	"ember_radius_m",
	"ember_wind",
	"ember_burst",
]
## Brighter than white, so that they glow over smoke and in the dark.
const COLOUR := Color(3.0, 0.6, 0.06)
const HOT := Color(6.0, 2.4, 0.5)

## The draw meshes by ember size.
static var _draws := {}

## Heat level shown; -1 before the first show_level().
var level := -1
## Embers shown at this level.
var count := 0
## The one-shot burst for added fuel.
var burst_fx: GPUParticles3D

var _cfg := {}
var _factor := 1.0


## Uses the "fire_fx" tuning group; `phone`: the phone path. False when keys
## are missing.
func setup(cfg: Dictionary, phone: bool) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	_factor = float(cfg.embers_phone) if phone else 1.0
	var top := 0.0
	for n: Variant in cfg.embers_by_level:
		top = maxf(top, float(n))
	amount = maxi(1, ceili(top * _factor))
	lifetime = float(cfg.ember_life_s)
	local_coords = false
	process_material = _process_material(cfg)
	draw_pass_1 = _shared_draw(cfg)
	var rise := float(cfg.ember_rise_ms) * lifetime
	visibility_aabb = AABB(Vector3(-rise, 0.0, -rise), Vector3(2.0 * rise, rise * 1.5, 2.0 * rise))
	burst_fx = GPUParticles3D.new()
	burst_fx.one_shot = true
	burst_fx.explosiveness = 1.0
	burst_fx.emitting = false
	burst_fx.local_coords = false
	burst_fx.amount = maxi(1, ceili(float(cfg.ember_burst) * _factor))
	burst_fx.lifetime = lifetime
	burst_fx.process_material = process_material
	burst_fx.draw_pass_1 = draw_pass_1
	burst_fx.visibility_aabb = visibility_aabb
	add_child(burst_fx)
	show_level(0)
	return true


## Shows heat level `lv` (clamped to the table).
func show_level(lv: int) -> void:
	var table: Array = _cfg.embers_by_level
	level = lv
	count = roundi(float(table[clampi(lv, 0, table.size() - 1)]) * _factor)
	amount_ratio = clampf(float(count) / amount, 0.0, 1.0)
	emitting = count > 0


## Pushes the embers toward the horizontal part of `dir` for the effective
## wind `w_eff` (m/s).
func set_wind(dir: Vector3, w_eff: float) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length() > 1e-6 else Vector3.ZERO
	var pm := process_material as ParticleProcessMaterial
	pm.gravity = flat * maxf(w_eff, 0.0) * float(_cfg.ember_wind)


## A burst of embers (fuel added).
func burst() -> void:
	burst_fx.restart()


static func _process_material(cfg: Dictionary) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = float(cfg.ember_radius_m)
	pm.direction = Vector3.UP
	pm.spread = 20.0
	pm.initial_velocity_min = float(cfg.ember_rise_ms) * 0.6
	pm.initial_velocity_max = float(cfg.ember_rise_ms)
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	pm.turbulence_noise_scale = 2.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	var fade := Gradient.new()
	fade.set_color(0, HOT)
	fade.set_color(1, Color(COLOUR, 0.0))
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	fade_tex.use_hdr = true
	pm.color_ramp = fade_tex
	return pm


## One small glowing quad shared by all fires.
static func _shared_draw(cfg: Dictionary) -> QuadMesh:
	var size := float(cfg.ember_size_m)
	if _draws.has(size):
		return _draws[size]
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _round_glow()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = mat
	_draws[size] = quad
	return quad


## A soft round spot, white in the middle and clear at the rim.
static func _round_glow() -> GradientTexture2D:
	var fall := Gradient.new()
	fall.set_color(0, Color.WHITE)
	fall.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fall.add_point(0.35, Color(1.0, 1.0, 1.0, 0.75))
	var spot := GradientTexture2D.new()
	spot.width = 16
	spot.height = 16
	spot.fill = GradientTexture2D.FILL_RADIAL
	spot.fill_from = Vector2(0.5, 0.5)
	spot.fill_to = Vector2(1.0, 0.5)
	spot.gradient = fall
	return spot
