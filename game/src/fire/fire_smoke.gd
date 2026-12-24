class_name FireSmoke
extends GPUParticles3D
## Smoke of one fire (09 §8): soft lit billboards, grey to transparent
## (smoke_colour, which may carry an alpha: #RRGGBBAA), that grow, rise at
## smoke_rise_ms and bend with the wind (smoke_wind × w_eff m/s² sideways).
## The count follows the heat level (smoke_by_level[level],
## × smoke_phone on the phone path) and a damp lay adds up to smoke_wet of it
## (× (1 + smoke_wet · wetness)). The system is sized for the largest count;
## changes only set the shown share (amount_ratio), so it never restarts.
## Under a ceiling the puffs live just until they reach it.
## The draw mesh is shared by all fires. Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = [
	"smoke_by_level",
	"smoke_phone",
	"smoke_wet",
	"smoke_life_s",
	"smoke_rise_ms",
	"smoke_size_m",
	"smoke_wind",
	"smoke_colour",
]

## The shortest life of a puff, however low the ceiling (s).
const LEAST_LIFE_S := 0.5

static var _draw: QuadMesh

## Heat level and lay wetness shown.
var level := 0
var wetness := 0.0
## Smoke puffs shown now.
var count := 0

var _cfg := {}
var _factor := 1.0


## Uses the "fire_fx" tuning group; `phone`: the phone path. False when keys
## are missing.
func setup(cfg: Dictionary, phone: bool) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	_factor = float(cfg.smoke_phone) if phone else 1.0
	var top := 0.0
	for n: Variant in cfg.smoke_by_level:
		top = maxf(top, float(n))
	amount = maxi(1, ceili(top * (1.0 + float(cfg.smoke_wet)) * _factor))
	lifetime = float(cfg.smoke_life_s)
	local_coords = false
	process_material = _process_material(cfg)
	draw_pass_1 = _shared_draw(cfg)
	var rise := float(cfg.smoke_rise_ms) * lifetime
	visibility_aabb = AABB(Vector3(-rise, 0.0, -rise), Vector3(2.0 * rise, rise * 1.2, 2.0 * rise))
	show_level(0)
	return true


## Shows heat level `lv` (clamped to the table) over a lay of `wet` (0..1).
func show_level(lv: int, wet := 0.0) -> void:
	var table: Array = _cfg.smoke_by_level
	level = lv
	wetness = clampf(wet, 0.0, 1.0)
	var base := float(table[clampi(lv, 0, table.size() - 1)])
	count = roundi(base * (1.0 + float(_cfg.smoke_wet) * wetness) * _factor)
	_show_count()


## Ends the smoke at a ceiling `height_m` above the fire; INF: open sky.
func set_ceiling(height_m: float) -> void:
	var life := height_m / float(_cfg.smoke_rise_ms)
	life = clampf(life, LEAST_LIFE_S, float(_cfg.smoke_life_s))
	if not is_equal_approx(life, lifetime):
		lifetime = life
		_show_count()


## As many puffs as fit the level: fewer when they live shorter, so that the
## smoke is as dense as in the open.
func _show_count() -> void:
	var share := lifetime / float(_cfg.smoke_life_s)
	amount_ratio = clampf(float(count) / amount * share, 0.0, 1.0)
	emitting = count > 0


## Bends the smoke toward the horizontal part of `dir` for the effective
## wind `w_eff` (m/s).
func set_wind(dir: Vector3, w_eff: float) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length() > 1e-6 else Vector3.ZERO
	var pm := process_material as ParticleProcessMaterial
	pm.gravity = flat * maxf(w_eff, 0.0) * float(_cfg.smoke_wind)


static func _process_material(cfg: Dictionary) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = float(cfg.smoke_size_m) * 0.3
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = float(cfg.smoke_rise_ms)
	pm.initial_velocity_max = float(cfg.smoke_rise_ms)
	pm.gravity = Vector3.ZERO
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_curve = grow_tex
	var grey := Color.from_string(str(cfg.smoke_colour), Color.GRAY)
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	fade.colors = PackedColorArray([Color(grey, 0.0), grey, Color(grey, 0.0)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	pm.color_ramp = fade_tex
	return pm


## One soft, lit billboard shared by all fires.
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
	_draw.size = Vector2.ONE * float(cfg.smoke_size_m)
	_draw.material = mat
	return _draw
