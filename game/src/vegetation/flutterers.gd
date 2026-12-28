class_name Flutterers
extends MultiMeshInstance3D
## Small winged things that go from flower to flower around the player: by
## day, in dry and calm weather, over the biomes of the "flutterers" tuning.
## One draw call. They rest on a flower for a while, take a wavering way to the
## next one and make off when somebody comes near.

const SHADER := "res://shaders/flutter.gdshader"
## Seconds one takes to appear or to vanish.
const FADE_S := 0.8
## Closer than this they fly up (m).
const SHY_M := 1.3
## Metres a flight goes, at least and at most.
const HOP := Vector2(1.5, 6.0)
const REST_S := Vector2(0.8, 4.0)
## Height over the ground they rest and fly at.
const HEIGHT := Vector2(0.75, 1.35)

## Whether they fly now, and whether flowers grow at an engine position.
var lively: Callable
var grows: Callable
## Height of the ground at engine x and z.
var ground: Callable

var _all: Array[One] = []
var _radius := 14.0
var _speed := 1.2
var _rng := RandomNumberGenerator.new()
var _t := 0.0


class One:
	var at := Vector3.ZERO
	var to := Vector3.ZERO
	var rest_s := 0.0
	var size := 0.0
	var beat := 0.0
	var tone := 0.0
	var placed := false


static func create(cfg: Dictionary, on: Callable, over: Callable, height: Callable) -> Flutterers:
	var f := Flutterers.new()
	f.name = "Flutterers"
	f.lively = on
	f.grows = over
	f.ground = height
	f._setup(cfg)
	return f


func _setup(cfg: Dictionary) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_radius = float(cfg.radius_m)
	_speed = float(cfg.speed_mps)
	_rng.seed = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = wings(float(cfg.span_m))
	mm.instance_count = int(cfg.count)
	multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	var tones: Array[Color] = []
	for i in 4:
		tones.append(Color.html(cfg.colours[i % (cfg.colours as Array).size()]))
	m.set_shader_parameter("colours", tones)
	material_override = m
	for i in mm.instance_count:
		var one := One.new()
		one.beat = _rng.randf()
		one.tone = _rng.randf()
		_all.append(one)
	visible = false


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		step(delta, cam.global_position)


## Moves all of them on by `delta` seconds around a viewer at `eye`.
func step(delta: float, eye: Vector3) -> void:
	_t += delta
	var on: bool = lively.call() and grows.call(eye)
	var shown := 0
	for i in _all.size():
		var one := _all[i]
		_move(one, delta, eye, on)
		shown += int(one.size > 0.0)
		var ahead := one.to - one.at
		ahead.y = 0.0
		var flying := one.rest_s <= 0.0
		var face := Basis.IDENTITY
		if ahead.length_squared() > 0.0001:
			face = Basis.looking_at(ahead, Vector3.UP)
		var at := one.at
		if flying:  # it wavers up and down and from side to side
			var k := _t * 6.0 + one.beat * TAU
			at += Vector3.UP * 0.07 * sin(k) + face.x * 0.09 * sin(k * 0.53)
		multimesh.set_instance_transform(i, Transform3D(face, at))
		multimesh.set_instance_custom_data(i, Color(one.beat, one.tone, float(flying), one.size))
	visible = shown > 0
	custom_aabb = AABB(eye, Vector3.ZERO).grow(_radius + HOP.y)


func _move(one: One, delta: float, eye: Vector3, on: bool) -> void:
	var away := Vector2(one.at.x - eye.x, one.at.z - eye.z)
	var stays := on and one.placed and away.length() < _radius * 1.15
	one.size = move_toward(one.size, 1.0 if stays else 0.0, delta / FADE_S)
	if not stays:
		one.placed = one.placed and one.size > 0.0
		if on and not one.placed:
			_place(one, eye)
		return
	if away.length() < SHY_M and (one.rest_s > 0.0 or one.at.distance_to(one.to) < 0.3):
		one.rest_s = 0.0
		var off := away.normalized() if away.length() > 0.01 else Vector2.RIGHT
		_aim(one, off.rotated(_rng.randf_range(-0.7, 0.7)) * HOP.y * 0.7)
	if one.rest_s > 0.0:
		one.rest_s -= delta
		if one.rest_s <= 0.0:
			var far := _rng.randf_range(HOP.x, HOP.y)
			_aim(one, Vector2.from_angle(_rng.randf() * TAU) * far)
		return
	one.at = one.at.move_toward(one.to, _speed * delta)
	if one.at.distance_to(one.to) < 0.02:
		one.rest_s = _rng.randf_range(REST_S.x, REST_S.y)


## The next flower lies `by` metres away; it stays where flowers grow.
func _aim(one: One, by: Vector2) -> void:
	var to := one.at + Vector3(by.x, 0.0, by.y)
	if not grows.call(to):
		to = one.at - Vector3(by.x, 0.0, by.y)
		if not grows.call(to):
			to = one.at
	one.to = _over_ground(to)


func _place(one: One, eye: Vector3) -> void:
	var by := Vector2.from_angle(_rng.randf() * TAU) * _radius * sqrt(_rng.randf_range(0.03, 1.0))
	var at := eye + Vector3(by.x, 0.0, by.y)
	if not grows.call(at):
		return  # another try in the next frame
	one.at = _over_ground(at)
	one.to = one.at
	one.rest_s = _rng.randf_range(0.0, REST_S.y)
	one.placed = true


func _over_ground(at: Vector3) -> Vector3:
	at.y = float(ground.call(at.x, at.z)) + _rng.randf_range(HEIGHT.x, HEIGHT.y)
	return at


## Two wings of two parts each, 8 triangles, `span` wide, looking along -Z.
static func wings(span: float) -> ArrayMesh:
	var h := span * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		var root := Vector3(s * 0.001, 0.0, 0.0)
		var fore: Array[Vector3] = [
			root,
			Vector3(s * 0.75, 0.0, -0.95) * h,
			Vector3(s, 0.0, -0.55) * h,
			Vector3(s * 0.75, 0.0, 0.0) * h
		]
		var hind: Array[Vector3] = [
			root,
			Vector3(s * 0.75, 0.0, 0.05) * h,
			Vector3(s * 0.7, 0.0, 0.6) * h,
			Vector3(s * 0.3, 0.0, 0.75) * h
		]
		for part: Array[Vector3] in [fore, hind]:
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(0.0 if k == 0 else 1.0, 0.0))
				st.add_vertex(part[k])
	return st.commit()
