class_name Birds
extends MultiMeshInstance3D
## Small flocks of birds circling in the sky around the viewer. Far shapes
## only: one MultiMesh, one draw call, no shadows. A flock flies around its
## own centre, which moves on when the viewer has gone out of its range; a
## bird keeps a loose, slowly changing place in its flock. The wings beat in
## the shader, with pauses to glide. By day and in clear enough weather only.
## Numbers: the "birds" tuning group.

const SHADER := "res://shaders/bird.gdshader"
const KEYS: Array[String] = [
	"flocks",
	"per_flock",
	"span_m",
	"height_min_m",
	"height_max_m",
	"circle_m",
	"range_m",
	"spread_m",
	"speed_mps",
	"min_visibility_m",
]
## The flocks turn up at this sun height (sine of its elevation).
const SUN_UP := 0.02

var errors: PackedStringArray = []

var _cfg := {}
var _t := 0.0
## One per flock: centre (Vector3), radius, angle, turn direction.
var _flocks: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


## Builds the flocks from `cfg` (the "birds" tuning group), placed by
## `seed_value`; false with `errors` when a number is missing.
func setup(cfg: Dictionary, seed_value := 1) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("birds: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	_rng.seed = seed_value
	_flocks.clear()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = bird_mesh(float(cfg.span_m))
	mm.instance_count = int(cfg.flocks) * int(cfg.per_flock)
	for i in mm.instance_count:
		var c := Color(_rng.randf(), _rng.randf_range(0.85, 1.2), 0.0, 0.0)
		mm.set_instance_custom_data(i, c)  # phase and rate of the wing beat
	multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	material_override = m
	visible = false
	return true


## Moves the flocks on by `delta` seconds around a viewer at `eye`; `sun_y`
## is the sine of the sun's elevation, `visibility_m` how far one can see
## (0: no limit).
func fly(delta: float, eye: Vector3, sun_y: float, visibility_m: float) -> void:
	if multimesh == null:
		return
	var clear := visibility_m <= 0.0 or visibility_m >= float(_cfg.min_visibility_m)
	visible = sun_y > SUN_UP and clear
	if not visible:
		return
	_t += delta
	while _flocks.size() < int(_cfg.flocks):
		_flocks.append(_new_flock(eye, 0.2))
	var per := int(_cfg.per_flock)
	for f in _flocks.size():
		var flock := _flocks[f]
		var away: Vector3 = flock.centre - eye
		if Vector2(away.x, away.z).length() > float(_cfg.range_m):
			flock = _new_flock(eye, 0.7)
			_flocks[f] = flock
		flock.angle += flock.turn * float(_cfg.speed_mps) / flock.radius * delta
		for i in per:
			multimesh.set_instance_transform(f * per + i, place_of(f * per + i))
	custom_aabb = _bounds()


## Where bird `i` is now on its flock's circle, looking along its flight.
func place_of(i: int) -> Transform3D:
	var flock := _flocks[i / int(_cfg.per_flock)]
	var s := float(_cfg.spread_m)
	var k := float(i) * 2.399
	var lag := absf(sin(k * 1.7)) * s
	var a: float = flock.angle - flock.turn * lag / flock.radius
	var r: float = flock.radius + s * 0.6 * sin(k + _t * 0.13)
	var up := s * 0.35 * sin(k * 2.3 + _t * 0.21)
	var out := Vector3(cos(a), 0.0, sin(a))
	var ahead: Vector3 = Vector3(-out.z, 0.0, out.x) * flock.turn
	var pos: Vector3 = flock.centre + out * r + Vector3.UP * up
	var bank := Vector3.UP - out * 0.35  # leaning into the turn
	return Transform3D(Basis.looking_at(ahead, bank), pos)


## A flock whose centre lies up to `share` of the range from `eye`.
func _new_flock(eye: Vector3, share: float) -> Dictionary:
	var a := _rng.randf() * TAU
	var d := float(_cfg.range_m) * share * _rng.randf_range(0.4, 1.0)
	var h := _rng.randf_range(float(_cfg.height_min_m), float(_cfg.height_max_m))
	return {
		"centre": eye + Vector3(cos(a) * d, h, sin(a) * d),
		"radius": float(_cfg.circle_m) * _rng.randf_range(0.6, 1.3),
		"angle": _rng.randf() * TAU,
		"turn": 1.0 if _rng.randf() < 0.5 else -1.0,
	}


func _bounds() -> AABB:
	var box := AABB(_flocks[0].centre, Vector3.ZERO)
	for flock in _flocks:
		box = box.merge(AABB(flock.centre, Vector3.ZERO).grow(flock.radius + _cfg.spread_m * 2.0))
	return box


## A bird of wing span `span` looking along -Z: a slim body with a tail and
## two wings of two parts each, 10 triangles. COLOR.r is how far out on the
## wing a corner lies (0 at the body, 1 at the tip).
static func bird_mesh(span: float) -> ArrayMesh:
	var h := span / 2.0
	var nose := Vector3(0.0, 0.0, -0.3) * span
	var tail := Vector3(0.0, 0.0, 0.32) * span
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(p: Array, c: Array) -> void:
		for i in 3:
			st.set_color(Color(c[i], 0.0, 0.0))
			st.add_vertex(p[i])
	for side: float in [-1.0, 1.0]:
		var hip := Vector3(side * 0.05 * span, 0.0, 0.0)
		tri.call([nose, hip, tail], [0.0, 0.0, 0.0])
		tri.call([tail * 0.7, tail + hip * 1.4, tail], [0.0, 0.0, 0.0])
		var mid_front := Vector3(side * h * 0.5, 0.0, -0.13 * span)
		var mid_back := Vector3(side * h * 0.5, 0.0, 0.04 * span)
		var tip := Vector3(side * h, 0.0, 0.06 * span)
		var front := Vector3(0.0, 0.0, -0.1 * span)
		var back := Vector3(0.0, 0.0, 0.1 * span)
		tri.call([front, mid_front, back], [0.0, 0.5, 0.0])
		tri.call([back, mid_front, mid_back], [0.0, 0.5, 0.5])
		tri.call([mid_front, tip, mid_back], [0.5, 1.0, 0.5])
	return st.commit()
