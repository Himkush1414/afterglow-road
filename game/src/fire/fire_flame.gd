class_name FireFlame
extends Node3D
## Flame cards of one fire (09 §8): `cards` crossed cards (`cards_phone` on
## the phone path) that share one mesh and one material across all fires.
## The height comes from the heat level (`flame_m[level]`; 0: no flame, e.g.
## glow-only embers); the top leans downwind by atan(w_eff / lean_ms),
## capped at lean_max_deg (08 §5.3). Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = [
	"flame_m", "cards", "cards_phone", "width_ratio", "intensity", "lean_ms", "lean_max_deg"
]
const SHADER := preload("res://shaders/fire.gdshader")
const NOISE_PX := 128
const NOISE_SEEDS := {"noise_a": 11, "noise_b": 23}

static var _mesh: QuadMesh

var cards: Array[MeshInstance3D] = []
## Heat level shown; -1 before the first show_level().
var level := -1
## Current flame height in metres and lean in radians.
var height_m := 0.0
var lean_rad := 0.0

var _cfg := {}


## Builds the cards from the "fire_fx" tuning group; `phone`: the phone
## path; `seed` varies the noise between fires. False when keys are missing.
func setup(cfg: Dictionary, phone: bool, seed := 0.0) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	var n := maxi(1, int(cfg.cards_phone if phone else cfg.cards))
	var top := 0.0
	for h: Variant in cfg.flame_m:
		top = maxf(top, float(h))
	var reach := top * tan(deg_to_rad(float(cfg.lean_max_deg))) + top
	for i in n:
		var card := MeshInstance3D.new()
		card.mesh = _shared_mesh(cfg)
		card.rotation.y = PI * i / n
		card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		card.custom_aabb = AABB(
			Vector3(-reach, 0.0, -reach), Vector3(2.0 * reach, top, 2.0 * reach)
		)
		card.set_instance_shader_parameter("seed", seed + 0.37 * i)
		add_child(card)
		cards.append(card)
	show_level(0)
	return true


## Shows heat level `lv` (clamped to the table).
func show_level(lv: int) -> void:
	level = lv
	show_height(height_of(lv))


## Flame height of heat level `lv` (clamped to the table).
func height_of(lv: int) -> float:
	var table: Array = _cfg.flame_m
	return float(table[clampi(lv, 0, table.size() - 1)])


## Shows a flame `h` metres tall (0: none), e.g. one growing while lit.
func show_height(h: float) -> void:
	height_m = maxf(h, 0.0)
	visible = height_m > 0.0
	for card in cards:
		card.set_instance_shader_parameter("flame_height", height_m)


## Leans the top toward the horizontal part of `dir` (world space) for the
## effective wind `w_eff` (m/s).
func set_wind(dir: Vector3, w_eff: float) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length() > 1e-6 else Vector3.RIGHT
	var cap := deg_to_rad(float(_cfg.lean_max_deg))
	lean_rad = minf(atan(maxf(w_eff, 0.0) / float(_cfg.lean_ms)), cap)
	for card in cards:
		card.set_instance_shader_parameter("lean", lean_rad)
		card.set_instance_shader_parameter("wind_dir", flat)


## One unit quad (base at the origin) with the flame material, shared by all
## fires; the noise textures are made once.
static func _shared_mesh(cfg: Dictionary) -> QuadMesh:
	if _mesh != null:
		return _mesh
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("intensity", float(cfg.intensity))
	mat.set_shader_parameter("width_ratio", float(cfg.width_ratio))
	for key: String in NOISE_SEEDS:
		var tex := NoiseTexture2D.new()
		tex.width = NOISE_PX
		tex.height = NOISE_PX
		tex.seamless = true
		var noise := FastNoiseLite.new()
		noise.seed = NOISE_SEEDS[key]
		tex.noise = noise
		mat.set_shader_parameter(key, tex)
	_mesh = QuadMesh.new()
	_mesh.center_offset = Vector3(0.0, 0.5, 0.0)
	_mesh.material = mat
	return _mesh
