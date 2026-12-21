class_name HitChips
extends CPUParticles3D
## Chips that fly off what a tool hits: one burst from the struck point,
## away from the surface, when the tool works on the target. The colour goes
## by the tool class the target needs; a class without a colour gives none.
## Numbers: the "chips" object of the "gathering" tuning (Q-288).

const KEYS: Array[String] = ["amount", "life_s", "size_m", "speed_ms", "colours"]
## How far the burst opens around the surface normal (degrees).
const SPREAD_DEG := 38.0
## The burst starts this far off the surface (m).
const OFF_M := 0.02

var _colours := {}


## Uses the "chips" tuning `cfg`; false when numbers are missing (no chips).
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_colours = cfg.colours
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	local_coords = false
	one_shot = true
	explosiveness = 0.95
	emitting = false
	amount = maxi(1, int(cfg.amount))
	lifetime = float(cfg.life_s)
	spread = SPREAD_DEG
	gravity = Vector3(0.0, -9.8, 0.0)
	initial_velocity_min = float(cfg.speed_ms) * 0.4
	initial_velocity_max = float(cfg.speed_ms)
	angle_max = 360.0
	angular_velocity_min = -500.0
	angular_velocity_max = 500.0
	scale_amount_min = 0.35
	scale_amount_max = 1.0
	var chip := BoxMesh.new()
	chip.size = Vector3(1.0, 0.25, 0.6) * float(cfg.size_m)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mat.metallic_specular = 0.2
	chip.material = mat
	mesh = chip
	return true


## Whether hits on targets for `tool_class` throw chips.
func has_chips(tool_class: StringName) -> bool:
	return _colours.has(String(tool_class))


## One burst for a hit: `touched` as ToolHit.cast gives it, `target` what
## was hit (null: nothing to work on), `outcome` of ToolUse.resolve.
func burst(touched: Dictionary, target: ToolTarget, outcome: StringName) -> void:
	if target == null or not has_chips(target.tool_class) or not touched.has("point"):
		return
	if outcome != ToolUse.HIT and outcome != ToolUse.BROKE:
		return
	var c: Array = _colours[String(target.tool_class)]
	color = Color(float(c[0]), float(c[1]), float(c[2]))
	direction = touched.normal
	global_position = (touched.point as Vector3) + (touched.normal as Vector3) * OFF_M
	restart()
