class_name BreathPuffs
extends GPUParticles3D
## Breath puffs (10 §2 rule 9, Q-184): a soft puff in front of the mouth once
## every every_s while the air at the player is below below_c. Built once at
## load under the first-person camera (03 §15.2 rule 3); the puffs are left
## in the world and drift forward, grow and fade over life_s. Numbers: the
## "breath" tuning group; without it the node stays off.

const KEYS: Array[String] = [
	"below_c", "every_s", "life_s", "amount", "size_m", "alpha", "forward_m", "down_m", "drift_ms"
]

## Pixels of the picture of one puff, each way.
const WISP_PX := 48
## Pull of the wind (m/s² for each m/s), up to this wind.
const WIND_PULL := 0.8
const MAX_WIND_MS := 8.0

## Whether the air is cold enough, set each vitals tick.
var cold := false
## Puffs started so far (tests).
var puffs := 0

var _cfg := {}
var _since := INF  # seconds since the last puff; INF: the next cold breath shows at once


func _init() -> void:
	emitting = false
	one_shot = true
	explosiveness = 0.8
	local_coords = false


## Uses the "breath" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	amount = maxi(1, int(cfg.amount))
	lifetime = float(cfg.life_s)
	position = Vector3(0.0, -float(cfg.down_m), -float(cfg.forward_m))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 0.1, -1.0)
	pm.spread = 30.0
	pm.initial_velocity_min = float(cfg.drift_ms) * 0.7
	pm.initial_velocity_max = float(cfg.drift_ms)
	pm.gravity = Vector3.ZERO
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	pm.damping_min = float(cfg.drift_ms)
	pm.damping_max = float(cfg.drift_ms)
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_curve = grow_tex
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, float(cfg.alpha)))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	pm.color_ramp = fade_tex
	process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * float(cfg.size_m)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# lit, so a puff is not a lamp in the dark; light also passes through it
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.backlight_enabled = true
	mat.backlight = Color(0.6, 0.6, 0.6)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = ImageTexture.create_from_image(wisp())
	quad.material = mat
	draw_pass_1 = quad
	return true


## Torn vapour: thick and thin places that end in nothing toward the rim.
static func wisp() -> Image:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_octaves = 4
	var img := Image.create(WISP_PX, WISP_PX, false, Image.FORMAT_RGBA8)
	for y in WISP_PX:
		for x in WISP_PX:
			var off := Vector2(x + 0.5, y + 0.5) / (WISP_PX * 0.5) - Vector2.ONE
			var soft := 1.0 - smoothstep(0.0, 1.0, off.length())
			var torn := smoothstep(-0.3, 0.35, noise.get_noise_2d(x, y))
			img.set_pixel(x, y, Color(0.9, 0.92, 0.95, soft * torn))
	return img


## The wind (metres per second, flat) takes the breath along.
func carry(wind: Vector2) -> void:
	var pm := process_material as ParticleProcessMaterial
	if pm != null:
		pm.gravity = Vector3(wind.x, 0.0, wind.y).limit_length(MAX_WIND_MS) * WIND_PULL


## Whether the air at `air_c` °C shows breath.
func is_cold(air_c: float) -> bool:
	return not _cfg.is_empty() and air_c < float(_cfg.below_c)


## Advances `delta` seconds; starts a puff each every_s while cold. True when
## a puff started.
func tick(delta: float) -> bool:
	if _cfg.is_empty() or not cold:
		_since = INF
		return false
	_since += delta
	if _since < float(_cfg.every_s):
		return false
	_since = 0.0
	puffs += 1
	restart()
	return true


func _process(delta: float) -> void:
	tick(delta)
