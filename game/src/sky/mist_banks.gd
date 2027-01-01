class_name MistBanks
extends MultiMeshInstance3D
## Banks of mist in hollows and over water, and low clouds on high ground.
## The places are found in the terrain: a grid of cells around the viewer,
## each cell a hollow, a height or neither. Mist lies in the hollows at the
## hours of the tuning; clouds hang on the heights when the sky is covered,
## and at "height_hours" where the tuning has them.
## One MultiMesh, one draw call, no shadows. Numbers: the "mist" tuning.

enum { NOTHING, HOLLOW, HEIGHT }

const SHADER := "res://shaders/mist.gdshader"
const SHADER_SOFT := "res://shaders/mist_soft.gdshader"
const SHADER_FAR := "res://shaders/mist_far.gdshader"
const KEYS: Array[String] = [
	"cell_m",
	"radius_m",
	"count",
	"hollow_m",
	"height_m",
	"width_m",
	"mist_high_m",
	"cloud_high_m",
	"density",
	"near_m",
	"drift_m",
	"period_s",
	"hours",
	"fade_h",
	"cloud_cover",
]
## How far away the ground is compared with a cell to tell a hollow from a
## height, metres.
const HOLLOW_REACH_M := 45.0
const HEIGHT_REACH_M := 220.0
## Metres over which a bank fades where it meets the ground.
const SOFT_M := 9.0

var errors: PackedStringArray = []
## Strength of the mist in hollows and of the clouds on heights, 0..1.
var hollow_strength := 0.0
var height_strength := 0.0

var _cfg := {}
var _height_at := Callable()
var _depth_at := Callable()
var _origin := Vector2i(1 << 30, 0)
## Cell -> [kind, position, phase].
var _cells := {}
var _shown: Array = []


## Places are looked up with height_at(x, z) and depth_at(position), engine
## coordinates; `amount` scales the number of banks (quality), `soft` picks
## the shader that reads the depth texture. False and `errors` when a number
## is missing.
func setup(
	cfg: Dictionary, height_at: Callable, depth_at: Callable, amount: float, soft: bool
) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("mist: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	_height_at = height_at
	_depth_at = depth_at
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = maxi(1, roundi(int(cfg.count) * amount))
	mm.visible_instance_count = 0
	multimesh = mm
	var m := ShaderMaterial.new()
	if cfg.has("lit"):
		m.shader = load(SHADER_FAR)
	else:
		m.shader = load(SHADER_SOFT if soft else SHADER)
	for key: String in ["density", "near_m", "drift_m", "period_s"]:
		m.set_shader_parameter(key, float(cfg[key]))
	m.set_shader_parameter("soft_m", float(cfg.get("soft_m", SOFT_M)))
	material_override = m
	visible = false
	return true


## Strength of the mist at clock `hours`: the strongest of the windows
## [from, to, strength], each fading in and out over fade_h outside it.
static func hour_strength(hours: float, windows: Array, fade_h: float) -> float:
	var best := 0.0
	for w: Array in windows:
		var middle := (float(w[0]) + float(w[1])) * 0.5
		var half := (float(w[1]) - float(w[0])) * 0.5
		var off := absf(wrapf(hours - middle, -12.0, 12.0)) - half
		best = maxf(best, float(w[2]) * (1.0 - clampf(off / maxf(fade_h, 0.001), 0.0, 1.0)))
	return best


## Takes the hour, the weather and the light of one game minute. `misty`:
## whether mist may form in the hollows in this weather.
func light(hours: float, cover: float, misty: bool, now: Dictionary) -> void:
	if multimesh == null:
		return
	hollow_strength = hour_strength(hours, _cfg.hours, float(_cfg.fade_h)) if misty else 0.0
	var covered: Array = _cfg.cloud_cover
	height_strength = smoothstep(float(covered[0]), float(covered[1]), cover)
	var mornings: Array = _cfg.get("height_hours", [])
	height_strength = maxf(height_strength, hour_strength(hours, mornings, float(_cfg.fade_h)))
	var m := material_override as ShaderMaterial
	var sky: Color = now.horizon
	var day := smoothstep(-0.05, 0.15, (now.sun_dir as Vector3).y)
	# Under dark clouds no sun reaches them.
	var open := 1.0 - float(now.get("cloud_darkness", 0.0))
	var sunny: Color = (now.sun_colour as Color) * (0.75 * day * open * open)
	sky = SkyDome.rain_grey(sky, 1.0 - open)
	sunny += sky * lerpf(0.62, 0.4, open)
	m.set_shader_parameter("colour", sky.lerp(sunny, float(_cfg.get("lit", 0.0))))
	var up := day * (1.0 - cover * 0.8) * open
	m.set_shader_parameter("sun_colour", (now.sun_colour as Color) * up)
	m.set_shader_parameter("sun_dir", now.sun_dir)
	visible = hollow_strength > 0.0 or height_strength > 0.0
	_fill()


## Keeps the banks around a viewer at `eye`.
func follow(eye: Vector3) -> void:
	if multimesh == null or not visible:
		return
	var cell_m := float(_cfg.cell_m)
	var here := Vector2i(floori(eye.x / cell_m), floori(eye.z / cell_m))
	if here == _origin:
		return
	_origin = here
	var reach := ceili(float(_cfg.radius_m) / cell_m)
	var kept := {}
	var near: Array = []
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if dx * dx + dz * dz > reach * reach:
				continue
			var c := here + Vector2i(dx, dz)
			var place: Array = _cells[c] if _cells.has(c) else _look_at(c)
			kept[c] = place
			if int(place[0]) != NOTHING:
				near.append([dx * dx + dz * dz, place])
	_cells = kept
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_shown.clear()
	for entry: Array in near:
		_shown.append(entry[1])
	_fill()


## [kind, position, phase] of cell `c`: compares its ground with the ground
## around it; water counts as a hollow.
func _look_at(c: Vector2i) -> Array:
	var cell_m := float(_cfg.cell_m)
	var h := hash(c)
	var x := (c.x + 0.2 + 0.6 * float(h & 0xFF) / 255.0) * cell_m
	var z := (c.y + 0.2 + 0.6 * float((h >> 8) & 0xFF) / 255.0) * cell_m
	var phase := float((h >> 16) & 0xFF) / 255.0
	var y: float = _height_at.call(x, z)
	var at := Vector3(x, y, z)
	if float(_depth_at.call(at)) > 0.0:
		return [HOLLOW, at, phase]
	if _around(x, z, HOLLOW_REACH_M) - y > float(_cfg.hollow_m):
		return [HOLLOW, at, phase]
	var reach := float(_cfg.get("height_reach_m", HEIGHT_REACH_M))
	if y - _around(x, z, reach) > float(_cfg.height_m):
		return [HEIGHT, at, phase]
	return [NOTHING, at, phase]


func _around(x: float, z: float, reach: float) -> float:
	var sum: float = _height_at.call(x + reach, z)
	sum += float(_height_at.call(x - reach, z))
	sum += float(_height_at.call(x, z + reach))
	sum += float(_height_at.call(x, z - reach))
	return sum * 0.25


func _fill() -> void:
	var mm := multimesh
	var n := 0
	var wide: Array = _cfg.width_m
	for place: Array in _shown:
		if n >= mm.instance_count:
			break
		var hollow := int(place[0]) == HOLLOW
		var strength := hollow_strength if hollow else height_strength
		if strength <= 0.0:
			continue
		var phase: float = place[2]
		var highs: Array = _cfg.mist_high_m if hollow else _cfg.cloud_high_m
		var high := lerpf(float(highs[0]), float(highs[1]), phase)
		var width := lerpf(float(wide[0]), float(wide[1]), fmod(phase * 7.0, 1.0))
		var at: Vector3 = place[1]
		at.y += high * (0.25 if hollow else float(_cfg.get("lift", 0.7)))
		mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(width, high, width)), at))
		mm.set_instance_custom_data(n, Color(phase, strength, 0.0, 0.0))
		n += 1
	mm.visible_instance_count = n
