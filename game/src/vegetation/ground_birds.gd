class_name GroundBirds
extends MultiMeshInstance3D
## Small birds that come down in a group on open ground near the player, hop
## about and peck, and all burst up together when somebody comes too close.
## Who creeps gets nearer than who runs. By day and in dry weather only. One
## draw call. Numbers: the "ground_birds" tuning group.

## A group takes off (at its middle).
signal flushed(at: Vector3)

enum Doing { AWAY, COMING, DOWN, GOING }

const SHADER := "res://shaders/ground_bird.gdshader"
## Further away than this share of `away_m` a group gives up its place.
const LEFT_BEHIND := 1.6
## Seconds within which all of a group take off, one after the other.
const RIPPLE_S := 0.45
const REST_S := Vector2(0.5, 2.6)
## The mesh is the size of a sparrow; these are as big as a thrush.
const SIZE := 1.25
const HOP_S := 0.16
const HOP_M := Vector2(0.08, 0.22)
const PECK_S := 0.28
## Steeper ground than this (rise over run) is no place to land.
const STEEP := 0.35

## Whether they are about now, and whether an engine position suits them.
var about: Callable
var suits: Callable
## Height of the ground at engine x and z.
var ground: Callable

var _cfg := {}
var _groups: Array[Group] = []
var _rng := RandomNumberGenerator.new()
var _last_eye := Vector3.INF
var _pace := 0.0


class Group:
	var middle := Vector3.ZERO
	var doing := Doing.AWAY
	## Until the next group comes (AWAY).
	var wait_s := 0.0
	var birds: Array[Bird] = []


class Bird:
	## A flight or hop goes from `from` over `over` to `to` in `takes_s`.
	var from := Vector3.ZERO
	var over := Vector3.ZERO
	var to := Vector3.ZERO
	var gone_s := 0.0
	var takes_s := 0.0
	var flying := false
	var peck_s := 0.0
	var rest_s := 0.0
	var ahead := Vector3.FORWARD
	var at := Vector3.ZERO
	var shown := false
	var beat := 0.0
	var tone := 0.0


static func create(cfg: Dictionary, on: Callable, over: Callable, height: Callable) -> GroundBirds:
	var g := GroundBirds.new()
	g.name = "GroundBirds"
	g.about = on
	g.suits = over
	g.ground = height
	g._setup(cfg)
	return g


func _setup(cfg: Dictionary) -> void:
	_cfg = cfg
	_rng.seed = 11
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var per := int(cfg.per_group)
	for g in int(cfg.groups):
		var group := Group.new()
		group.wait_s = _rng.randf_range(0.0, 6.0)
		for i in per:
			var b := Bird.new()
			b.beat = _rng.randf()
			group.birds.append(b)
		_groups.append(group)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = bird_mesh()
	mm.instance_count = per * _groups.size()
	multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	for key: String in ["backs", "breasts", "caps"]:
		var tones: Array[Color] = []
		for i in 4:
			tones.append(Color.html(cfg[key][i % (cfg[key] as Array).size()]))
		m.set_shader_parameter(key, tones)
	material_override = m
	visible = false


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		step(delta, cam.global_position)


## Moves all of them on by `delta` seconds around a viewer at `eye`.
func step(delta: float, eye: Vector3) -> void:
	if _last_eye.is_finite() and delta > 0.0:
		_pace = lerpf(_pace, minf(_last_eye.distance_to(eye) / delta, 10.0), minf(delta * 5.0, 1.0))
	_last_eye = eye
	var on: bool = about.call()
	var i := 0
	var shown := 0
	for group in _groups:
		_lead(group, delta, eye, on)
		for b in group.birds:
			if b.shown:
				_live(b, delta, group)
				shown += 1
			_draw_one(i, b)
			i += 1
	visible = shown > 0
	if visible:
		custom_aabb = AABB(eye, Vector3.ZERO).grow(float(_cfg.away_m) * (LEFT_BEHIND + 1.0))


## How near one may come to a group now: a runner startles them sooner.
func shy_m() -> float:
	var share := clampf(inverse_lerp(0.8, 5.0, _pace), 0.0, 1.0)
	return lerpf(float(_cfg.shy_m[0]), float(_cfg.shy_m[1]), share)


func _lead(group: Group, delta: float, eye: Vector3, on: bool) -> void:
	if group.doing == Doing.AWAY:
		group.wait_s -= delta
		if on and group.wait_s <= 0.0:
			_arrive(group, eye)
		return
	if group.doing == Doing.GOING:
		if group.birds.all(func(b: Bird) -> bool: return not b.shown):
			group.doing = Doing.AWAY
			group.wait_s = _rng.randf_range(float(_cfg.back_s[0]), float(_cfg.back_s[1]))
		return
	var d := Vector2(group.middle.x - eye.x, group.middle.z - eye.z).length()
	if d > float(_cfg.away_m) * LEFT_BEHIND:
		for b in group.birds:
			b.shown = false
		group.doing = Doing.AWAY
		group.wait_s = _rng.randf_range(0.0, 3.0)
		return
	var near := shy_m()
	var close := group.birds.any(func(b: Bird) -> bool: return b.at.distance_to(eye) < near)
	if close or not on:
		_flush(group, eye)
	elif group.birds.all(func(b: Bird) -> bool: return not b.flying):
		group.doing = Doing.DOWN


## All of the group take off, away from `eye`.
func _flush(group: Group, eye: Vector3) -> void:
	group.doing = Doing.GOING
	var off := Vector3(group.middle.x - eye.x, 0.0, group.middle.z - eye.z)
	off = off.normalized() if off.length() > 0.1 else Vector3.FORWARD
	for b in group.birds:
		var way := off.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		var far := float(_cfg.away_m) * _rng.randf_range(0.8, 1.2)
		var end := b.at + way * far
		end.y = maxf(end.y, float(ground.call(end.x, end.z))) + _rng.randf_range(9.0, 16.0)
		var mid := b.at + way * far * 0.3 + Vector3.UP * _rng.randf_range(4.0, 7.0)
		_fly(b, mid, end)
		b.gone_s = -_rng.randf_range(0.0, RIPPLE_S)
	flushed.emit(group.middle)


## The group comes flying in to a place around `eye`, if a try finds one.
func _arrive(group: Group, eye: Vector3) -> void:
	var by := Vector2.from_angle(_rng.randf() * TAU)
	by *= _rng.randf_range(float(_cfg.land_m[0]), float(_cfg.land_m[1]))
	var at := _on_ground(eye + Vector3(by.x, 0.0, by.y))
	if not _good(at):
		group.wait_s = 0.4  # another try soon
		return
	group.middle = at
	group.doing = Doing.COMING
	var tone := _rng.randf()
	var out := Vector3(by.x, 0.0, by.y).normalized().rotated(
		Vector3.UP, _rng.randf_range(-1.0, 1.0)
	)
	for b in group.birds:
		b.tone = tone
		b.shown = true
		b.at = at + out * float(_cfg.away_m) + Vector3.UP * _rng.randf_range(10.0, 15.0)
		b.at += _aside(3.0)
		var to := _on_ground(at + _aside(float(_cfg.spread_m)))
		_fly(b, to + out * 6.0 + Vector3.UP * 2.0, to)
		b.gone_s = -_rng.randf_range(0.0, RIPPLE_S * 2.0)


func _fly(b: Bird, over: Vector3, to: Vector3) -> void:
	b.from = b.at
	b.over = over
	b.to = to
	b.flying = true
	b.peck_s = 0.0
	b.takes_s = (b.from.distance_to(over) + over.distance_to(to)) / float(_cfg.speed_mps)
	b.gone_s = 0.0


func _live(b: Bird, delta: float, group: Group) -> void:
	if b.takes_s > 0.0:
		_go_on(b, delta, group)
	elif b.peck_s > 0.0:
		b.peck_s -= delta
	else:
		b.rest_s -= delta
		if b.rest_s <= 0.0:
			_do_next(b, group)


func _go_on(b: Bird, delta: float, group: Group) -> void:
	b.gone_s += delta
	if b.gone_s >= b.takes_s:
		b.at = b.to
		b.takes_s = 0.0
		b.shown = not (b.flying and group.doing == Doing.GOING)
		b.flying = false
		return
	var t := maxf(b.gone_s, 0.0) / b.takes_s
	var before := b.at
	b.at = b.from.lerp(b.over, t).lerp(b.over.lerp(b.to, t), t)
	var way := b.at - before
	if way.length_squared() > 1e-8:
		b.ahead = way.normalized()


## On the ground: another peck, or one hop to another spot of the place.
func _do_next(b: Bird, group: Group) -> void:
	b.rest_s = _rng.randf_range(REST_S.x, REST_S.y) * (0.3 if _rng.randf() < 0.6 else 1.0)
	if _rng.randf() < 0.55:
		b.peck_s = PECK_S
		return
	var way := Vector3(b.ahead.x, 0.0, b.ahead.z)
	way = way.normalized() if way.length() > 0.01 else Vector3.FORWARD
	way = way.rotated(Vector3.UP, _rng.randf_range(-1.1, 1.1))
	var home := group.middle - b.at
	if Vector2(home.x, home.z).length() > float(_cfg.spread_m):
		way = Vector3(home.x, 0.0, home.z).normalized()
	b.from = b.at
	b.to = _on_ground(b.at + way * _rng.randf_range(HOP_M.x, HOP_M.y))
	b.over = (b.from + b.to) * 0.5 + Vector3.UP * 0.09
	b.takes_s = HOP_S
	b.gone_s = 0.0


func _draw_one(i: int, b: Bird) -> void:
	if not b.shown:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), b.at))
		return
	var up := b.flying and b.gone_s > 0.0
	var ahead := b.ahead
	ahead.y = clampf(ahead.y, -0.7, 0.7) if up else 0.0
	if ahead.length_squared() < 0.0001:
		ahead = Vector3.FORWARD
	var face := Basis.looking_at(ahead, Vector3.UP) * Basis.from_scale(Vector3.ONE * SIZE)
	multimesh.set_instance_transform(i, Transform3D(face, b.at))
	var down := sin(clampf(b.peck_s / PECK_S, 0.0, 1.0) * PI)
	multimesh.set_instance_custom_data(i, Color(b.beat, b.tone, float(up), down))


func _aside(within: float) -> Vector3:
	var by := Vector2.from_angle(_rng.randf() * TAU) * within * sqrt(_rng.randf())
	return Vector3(by.x, 0.0, by.y)


func _on_ground(at: Vector3) -> Vector3:
	return Vector3(at.x, float(ground.call(at.x, at.z)), at.z)


func _good(at: Vector3) -> bool:
	if not suits.call(at):
		return false
	var dx := float(ground.call(at.x + 1.0, at.z)) - float(ground.call(at.x - 1.0, at.z))
	var dz := float(ground.call(at.x, at.z + 1.0)) - float(ground.call(at.x, at.z - 1.0))
	return Vector2(dx, dz).length() * 0.5 < STEEP


## A bird about 16 cm long with its feet at the origin, looking along -Z; the
## wings are spread (the shader folds them). What COLOR says: see the shader.
static func bird_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# rings along the body: z, height, half width, half height
	var rings: Array[Vector4] = [
		Vector4(-0.088, 0.105, 0.003, 0.003),
		Vector4(-0.08, 0.107, 0.013, 0.013),
		Vector4(-0.062, 0.108, 0.019, 0.02),
		Vector4(-0.043, 0.098, 0.02, 0.023),
		Vector4(-0.02, 0.08, 0.027, 0.03),
		Vector4(0.012, 0.068, 0.028, 0.029),
		Vector4(0.042, 0.063, 0.017, 0.017),
		Vector4(0.06, 0.062, 0.007, 0.006),
	]
	const SIDES := 8
	for r in rings.size() - 1:
		for s in SIDES:
			for k: Vector2i in [
				Vector2i(0, 0),
				Vector2i(1, 0),
				Vector2i(1, 1),
				Vector2i(0, 0),
				Vector2i(1, 1),
				Vector2i(0, 1)
			]:
				var ring := rings[r + k.x]
				var a := TAU * (s + k.y) / SIDES
				var n := Vector3(sin(a), cos(a), 0.0)
				var tone := 0.0
				if r < 3 and n.y > -0.2:
					tone = 0.5
				elif n.y < 0.1:
					tone = 0.25
				st.set_normal(n)
				st.set_color(Color(0.0, tone, 0.0))
				st.add_vertex(Vector3(n.x * ring.z, ring.y + n.y * ring.w, ring.x))
	var tri := func(p: Array[Vector3], c: Array[Color]) -> void:
		for i in 3:
			st.set_normal(Vector3.UP)
			st.set_color(c[i])
			st.add_vertex(p[i])
	var dark := Color(0.0, 0.75, 0.0)
	var leg := Color(0.0, 0.75, 1.0)
	for s: float in [-1.0, 1.0]:
		var beak: Array[Vector3] = [
			Vector3(0.0, 0.103, -0.104),
			Vector3(s * 0.005, 0.105, -0.085),
			Vector3(0.0, 0.111, -0.085)
		]
		tri.call(beak, [dark, dark, dark] as Array[Color])
		var foot: Array[Vector3] = [
			Vector3(s * 0.012, 0.05, 0.004),
			Vector3(s * 0.015, 0.0, -0.012),
			Vector3(s * 0.015, 0.0, 0.004)
		]
		tri.call(foot, [leg, leg, leg] as Array[Color])
		var tail: Array[Vector3] = [
			Vector3(0.0, 0.066, 0.045), Vector3(s * 0.017, 0.056, 0.105), Vector3(0.0, 0.058, 0.098)
		]
		tri.call(tail, [Color(0.001, 0, 0), Color(0, 0, 0), Color(0, 0, 0)] as Array[Color])
		var y := 0.09
		var wing: Array[Vector3] = [
			Vector3(s * 0.012, y, -0.028),
			Vector3(s * 0.06, y, -0.04),
			Vector3(s * 0.125, y, -0.006),
			Vector3(s * 0.065, y, 0.026),
			Vector3(s * 0.012, y, 0.03)
		]
		for k: Array in [[0, 1, 4], [1, 3, 4], [1, 2, 3]]:
			var p: Array[Vector3] = []
			var c: Array[Color] = []
			for i: int in k:
				p.append(wing[i])
				c.append(Color(absf(wing[i].x) / 0.125, 0.0, 0.0))
			tri.call(p, c)
	return st.commit()
