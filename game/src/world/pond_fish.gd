class_name PondFish
extends MultiMeshInstance3D
## Large coloured fish to look at in still water, in shoals at set places.
## They glide slowly near the surface, turn away from the shore and stay
## within the range of their shoal; the strokes and the pattern of each coat
## are made by the shader. One MultiMesh, one draw call, no shadows; at rest
## and hidden while the viewer is far away. Numbers: the "pond_fish" tuning.

const SHADER := "res://shaders/pond_fish.gdshader"
const KEYS: Array[String] = [
	"shoals", "length_m", "depth_m", "clear_m", "speed_mps", "turn_deg_s", "see_m", "coats"
]
const COATS_MAX := 6
## Each fish looks where it goes this often.
const THINK_S := 0.35
## How far ahead it looks, in lengths of its body.
const AHEAD := 2.5
const SPOT_TRIES := 60

var errors: PackedStringArray = []

var _cfg := {}
var _water: Water
var _rng := RandomNumberGenerator.new()
var _fish: Array[Fish] = []


class Fish:
	var at := Vector3.ZERO  # engine position
	var home := Vector3.ZERO
	var reach := 0.0  # how far from home it goes
	var heading := 0.0
	var wish := 0.0  # the heading it turns to
	var speed := 0.0
	var deep := 0.0  # wanted depth below the surface
	var size := 1.0
	var wait := 0.0  # seconds until it looks again


## Adds the fish of the content to `parent`; none without their tuning.
static func add_to(parent: Node, world: WorldData, water: Water) -> void:
	var cfg := ContentDB.tuning("pond_fish")
	if cfg.is_empty():
		return
	var out := PondFish.new()
	out.name = "PondFish"
	parent.add_child(out)
	if not out.setup(cfg, world, water):
		Log.error("pond fish", "; ".join(out.errors))


## Puts the shoals of `cfg` into the water; false with `errors` when a number
## or the water at a place is missing.
func setup(cfg: Dictionary, world: WorldData, water: Water, seed_value := 1) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	_water = water
	_rng.seed = seed_value
	_fish.clear()
	for shoal: Dictionary in cfg.shoals:
		var home := world.map_to_world(Vector3(float(shoal.map[0]), 0.0, float(shoal.map[1])))
		for i in int(shoal.count):
			if not _add(home, float(shoal.range_m)):
				errors.append("no water for a shoal at %s" % [shoal.map])
				break
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = fish_mesh()
	mm.instance_count = _fish.size()
	multimesh = mm
	material_override = _material(cfg.coats)
	var coats: int = mini(cfg.coats.size(), COATS_MAX)
	for i in _fish.size():
		var coat := (float(i % coats) + 0.5) / COATS_MAX
		var vigour := _rng.randf_range(0.6, 1.0)
		mm.set_instance_custom_data(i, Color(_rng.randf(), coat, vigour, _rng.randf()))
		mm.set_instance_transform(i, _pose(_fish[i]))
	return errors.is_empty()


func count() -> int:
	return _fish.size()


## Where fish `i` is.
func position_of(i: int) -> Vector3:
	return _fish[i].at


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		swim(delta, cam.global_position)


## Moves the fish near a viewer at `eye` on by `delta` seconds.
func swim(delta: float, eye: Vector3) -> void:
	var near := false
	var see := float(_cfg.see_m)
	for i in _fish.size():
		var f := _fish[i]
		if eye.distance_squared_to(f.home) > (see + f.reach) * (see + f.reach):
			continue
		near = true
		_move(f, delta)
		multimesh.set_instance_transform(i, _pose(f))
	visible = near
	if near:
		custom_aabb = _bounds()


func _move(f: Fish, delta: float) -> void:
	f.wait -= delta
	if f.wait <= 0.0:
		f.wait = THINK_S * _rng.randf_range(0.8, 1.2)
		_look(f)
	var most := deg_to_rad(float(_cfg.turn_deg_s)) * delta
	f.heading += clampf(angle_difference(f.heading, f.wish), -most, most)
	var step := Vector3(sin(f.heading), 0.0, cos(f.heading)) * f.speed * delta
	if _water.depth_at(f.at + step) >= float(_cfg.clear_m):
		f.at += step
	var surface := _water.surface_y(f.at)
	var low := surface - _water.depth_at(f.at) + 0.3 * float(_cfg.clear_m)
	f.at.y = lerpf(f.at.y, maxf(surface - f.deep, low), minf(delta * 0.6, 1.0))


## Chooses where to turn: home when the water ends or the shoal is far, or
## else now and then a little to one side.
func _look(f: Fish) -> void:
	var ahead := f.at + Vector3(sin(f.heading), 0.0, cos(f.heading)) * f.size * AHEAD
	var back := f.home - f.at
	var away := Vector2(back.x, back.z).length()
	if _water.depth_at(ahead) < float(_cfg.clear_m) or away > f.reach:
		f.wish = atan2(back.x, back.z) + _rng.randf_range(-0.5, 0.5)
	else:
		f.wish += _rng.randf_range(-0.35, 0.35)
	if _rng.randf() < 0.04:
		f.deep = _between(_cfg.depth_m)
		f.speed = float(_cfg.speed_mps) * _rng.randf_range(0.35, 1.3)


func _add(home: Vector3, reach: float) -> bool:
	for k in SPOT_TRIES:
		var a := _rng.randf() * TAU
		var f := Fish.new()
		f.at = home + Vector3(sin(a), 0.0, cos(a)) * reach * sqrt(_rng.randf())
		var depth := _water.depth_at(f.at)
		if depth < float(_cfg.clear_m):
			continue
		f.home = Vector3(home.x, _water.surface_y(f.at), home.z)
		f.reach = reach
		f.heading = _rng.randf() * TAU
		f.wish = f.heading
		f.speed = float(_cfg.speed_mps) * _rng.randf_range(0.5, 1.2)
		f.deep = _between(_cfg.depth_m)
		f.size = _between(_cfg.length_m)
		f.wait = _rng.randf() * THINK_S
		f.at.y = _water.surface_y(f.at) - minf(f.deep, depth - 0.3 * float(_cfg.clear_m))
		_fish.append(f)
		return true
	return false


func _between(span: Array) -> float:
	return _rng.randf_range(float(span[0]), float(span[1]))


static func _pose(f: Fish) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, f.heading).scaled(Vector3.ONE * f.size), f.at)


func _bounds() -> AABB:
	var box := AABB(_fish[0].at, Vector3.ZERO)
	for f in _fish:
		box = box.expand(f.at)
	return box.grow(float(_cfg.length_m[1]))


func _material(coats: Array) -> ShaderMaterial:
	var ground := PackedColorArray()
	var patch := PackedColorArray()
	var mark := PackedColorArray()
	var share := PackedVector2Array()
	for k in COATS_MAX:
		var coat: Dictionary = coats[k % coats.size()]
		ground.append(Color.html(String(coat.ground)))
		patch.append(Color.html(String(coat.patch)))
		mark.append(Color.html(String(coat.mark)))
		share.append(Vector2(float(coat.patch_share), float(coat.mark_share)))
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	m.set_shader_parameter("coat_ground", ground)
	m.set_shader_parameter("coat_patch", patch)
	m.set_shader_parameter("coat_mark", mark)
	m.set_shader_parameter("coat_share", share)
	return m


## A fish one metre long with its nose at +z. UV.x runs from nose to tail,
## UV.y is 1 on fins.
static func fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 10
	# along the body, half width, half height
	var rings: Array[Vector3] = [
		Vector3(0.0, 0.012, 0.014),
		Vector3(0.03, 0.040, 0.040),
		Vector3(0.09, 0.066, 0.068),
		Vector3(0.18, 0.086, 0.094),
		Vector3(0.30, 0.092, 0.108),
		Vector3(0.44, 0.080, 0.100),
		Vector3(0.58, 0.056, 0.076),
		Vector3(0.70, 0.032, 0.050),
		Vector3(0.80, 0.014, 0.036),
	]
	for ring in rings:
		for i in SIDES:
			var a := TAU * i / SIDES
			var out := Vector3(sin(a) / ring.y, cos(a) / ring.z, 0.0).normalized()
			st.set_normal(out)
			st.set_uv(Vector2(ring.x, 0.0))
			st.add_vertex(Vector3(sin(a) * ring.y, cos(a) * ring.z, 0.5 - ring.x))
	for r in rings.size() - 1:
		for i in SIDES:
			var a := r * SIDES + i
			var b := r * SIDES + (i + 1) % SIDES
			for k: int in [a, a + SIDES, b, b, a + SIDES, b + SIDES]:
				st.add_index(k)
	var next := rings.size() * SIDES
	var fins: Array[PackedVector3Array] = [
		# tail, two lobes that open a little to the sides
		[Vector3(0, 0, -0.27), Vector3(0.03, 0.13, -0.5), Vector3(0.012, 0.03, -0.43)],
		[Vector3(0, 0, -0.27), Vector3(0.012, 0.03, -0.43), Vector3(-0.02, -0.11, -0.49)],
		[Vector3(0, 0, -0.27), Vector3(-0.045, 0.1, -0.49), Vector3(-0.012, 0.0, -0.42)],
		# back
		[Vector3(0, 0.1, 0.24), Vector3(0, 0.165, 0.14), Vector3(0, 0.1, 0.04)],
		[Vector3(0, 0.165, 0.14), Vector3(0, 0.12, -0.08), Vector3(0, 0.1, 0.04)],
		[Vector3(0, 0.1, 0.04), Vector3(0, 0.12, -0.08), Vector3(0, 0.07, -0.08)],
	]
	for side: float in [-1.0, 1.0]:  # two pairs of side fins
		(
			fins
			. append_array(
				[
					[
						Vector3(side * 0.07, -0.04, 0.3),
						Vector3(side * 0.21, -0.06, 0.21),
						Vector3(side * 0.17, -0.06, 0.12),
					],
					[
						Vector3(side * 0.07, -0.04, 0.3),
						Vector3(side * 0.17, -0.06, 0.12),
						Vector3(side * 0.08, -0.05, 0.22),
					],
					[
						Vector3(side * 0.05, -0.07, 0.0),
						Vector3(side * 0.12, -0.09, -0.09),
						Vector3(side * 0.05, -0.07, -0.06),
					],
				]
			)
		)
	for fin in fins:
		var facing := (fin[1] - fin[0]).cross(fin[2] - fin[0]).normalized()
		for p in fin:
			st.set_normal(facing if facing.y >= 0.0 else -facing)
			st.set_uv(Vector2(0.5 - p.z, 1.0))
			st.add_vertex(p)
			st.add_index(next)
			next += 1
	return st.commit()
