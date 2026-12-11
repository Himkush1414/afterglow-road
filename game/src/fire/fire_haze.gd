class_name FireHaze
extends MeshInstance3D
## Heat haze above one fire (09 §8; desktop only, 02 §2: none on the phone
## path): a camera-facing quad that bends the screen behind it. It starts at
## haze_base × the flame height of the level (fire_fx flame_m), is
## haze_scale × that height tall and haze_width × it wide, and is hidden
## where there is no flame. It is drawn before the flame (render priority
## −1) so the flame stays on top. Mesh and material are shared by all fires.
## Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = ["flame_m", "haze_base", "haze_scale", "haze_width", "haze_strength"]
const SHADER := preload("res://shaders/fire_haze.gdshader")
const NOISE_PX := 64
const NOISE_SEED := 31

static var _mesh: QuadMesh

## False on the phone path: nothing is built and the haze never shows.
var enabled := false
## Heat level shown; -1 before the first show_level().
var level := -1
var height_m := 0.0

var _cfg := {}


## Uses the "fire_fx" tuning group; `phone`: the phone path (no haze).
## False when keys are missing.
func setup(cfg: Dictionary, phone: bool) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	enabled = not phone
	visible = false
	if not enabled:
		return true
	mesh = _shared_mesh(cfg)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var top := 0.0
	for h: Variant in cfg.flame_m:
		top = maxf(top, float(h))
	var tall := top * (float(cfg.haze_base) + float(cfg.haze_scale))
	var wide := top * maxf(float(cfg.haze_width), float(cfg.haze_scale))
	custom_aabb = AABB(Vector3(-wide, -top, -wide), Vector3(2.0 * wide, tall + top, 2.0 * wide))
	show_level(0)
	return true


## Shows heat level `lv` (clamped to the flame table).
func show_level(lv: int) -> void:
	level = lv
	if not enabled:
		return
	var table: Array = _cfg.flame_m
	var flame := float(table[clampi(lv, 0, table.size() - 1)])
	height_m = flame * float(_cfg.haze_scale)
	position.y = flame * float(_cfg.haze_base)
	visible = height_m > 0.0
	set_instance_shader_parameter("haze_height", height_m)
	set_instance_shader_parameter("haze_width", flame * float(_cfg.haze_width))


static func _shared_mesh(cfg: Dictionary) -> QuadMesh:
	if _mesh != null:
		return _mesh
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.render_priority = -1
	mat.set_shader_parameter("strength", float(cfg.haze_strength))
	var tex := NoiseTexture2D.new()
	tex.width = NOISE_PX
	tex.height = NOISE_PX
	tex.seamless = true
	var noise := FastNoiseLite.new()
	noise.seed = NOISE_SEED
	tex.noise = noise
	mat.set_shader_parameter("noise", tex)
	_mesh = QuadMesh.new()
	_mesh.center_offset = Vector3(0.0, 0.5, 0.0)
	_mesh.material = mat
	return _mesh
