class_name AnimalBody
extends Node3D
## The body of a four-legged animal, made from numbers: rings lofted into a
## skin over a small skeleton (body, neck, head, tail, four two-part legs),
## one mesh and one draw. `move` steps it: walk or gallop by the ground
## covered, so the feet do not slide, head down to graze or up to listen.
## Numbers: a "look" object. Points are [ahead, up] metres in the animal's
## frame, which faces -Z; rings [ahead, up, half width, half height].

enum Bone { BODY, NECK, HEAD, TAIL, LEGS }

const BODY_SIDES := 12
const NECK_SIDES := 9
const LEG_SIDES := 8
## Legs in order: hind left, front left, hind right, front right.
const WALK_PHASES: Array[float] = [0.0, 0.25, 0.5, 0.75]
const RUN_PHASES: Array[float] = [0.0, 0.5, 0.12, 0.62]
## Seconds in which the pose follows a change.
const EASE_S := 0.22

static var _meshes := {}
static var _material: StandardMaterial3D

## 0 head up (alert), 1 head at the ground (grazing).
var graze := 0.0

var _look := {}
var _skel := Skeleton3D.new()
var _phase := 0.0
var _run := 0.0
var _go := 0.0
var _graze := 0.0
var _time := 0.0


## Builds the body from `look`; `shade` makes it lighter or darker.
func setup(look: Dictionary, shade := 1.0) -> void:
	_look = look
	add_child(_skel)
	var at := rests(look)
	for i in at.size():
		_skel.add_bone("b%d" % i)
		var parent := _parent(i)
		if parent >= 0:
			_skel.set_bone_parent(i, parent)
		var from: Vector3 = at[parent] if parent >= 0 else Vector3.ZERO
		_skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, at[i] - from))
	_skel.reset_bone_poses()
	var key := hash([look, snappedf(shade, 0.1)])
	if not _meshes.has(key):
		_meshes[key] = _skin_mesh(look, snappedf(shade, 0.1))
	var m := MeshInstance3D.new()
	m.mesh = _meshes[key]
	m.skin = _skel.create_skin_from_rest_transforms()
	_skel.add_child(m)
	m.skeleton = NodePath("..")
	_time = randf() * 10.0


static func _parent(bone: int) -> int:
	if bone == Bone.BODY:
		return -1
	if bone == Bone.HEAD:
		return Bone.NECK
	if bone >= Bone.LEGS and (bone - Bone.LEGS) % 2 == 1:
		return bone - 1
	return Bone.BODY


## The joints of `look` in the animal's frame, by bone.
static func rests(look: Dictionary) -> Array[Vector3]:
	var neck: Array = look.neck
	var out: Array[Vector3] = [
		_point(look.middle), _point(neck[0]), _point(neck[int(look.skull)]), _point(look.tail.at)
	]
	for i in 4:
		var leg: Dictionary = look.front if i % 2 == 1 else look.hind
		var x := float(leg.x) * (-1.0 if i < 2 else 1.0)
		for j: int in [0, int(leg.joint)]:
			out.append(_point(leg.rings[j]) + Vector3(x, 0.0, 0.0))
	return out


## Goes on by `delta` seconds at `speed` m/s; above `run_from` it gallops.
func move(delta: float, speed: float, run_from: float) -> void:
	var g: Dictionary = _look.gait
	var k := minf(delta / EASE_S, 1.0)
	_time += delta
	_run = lerpf(_run, 1.0 if speed > run_from or bool(g.get("hop", false)) else 0.0, k)
	_go = lerpf(_go, clampf(speed / maxf(float(g.full_ms), 0.1), 0.0, 1.0), k)
	_graze = lerpf(_graze, graze, k * 0.5)
	var stride := lerpf(float(g.stride_m), float(g.run_stride_m), _run)
	_phase = fposmod(_phase + speed * delta / stride, 1.0)
	_apply(g)


func _apply(g: Dictionary) -> void:
	var amount := smoothstep(0.0, 0.35, _go)
	var swing := deg_to_rad(lerpf(float(g.walk_deg), float(g.run_deg), _run)) * amount
	var bend := deg_to_rad(lerpf(float(g.walk_bend_deg), float(g.run_bend_deg), _run)) * amount
	var cycle := TAU * _phase
	var leap := maxf(0.0, sin(cycle + 0.6)) * float(g.bounce_m) * _run * amount
	var pitch := sin(cycle) * deg_to_rad(float(g.pitch_deg)) * _run * amount
	var breath := sin(_time * 2.2) * 0.012 * (1.0 - amount)
	var base := _skel.get_bone_rest(Bone.BODY).origin
	_skel.set_bone_pose_position(Bone.BODY, base + Vector3(0.0, leap, 0.0))
	_turn(Bone.BODY, pitch + breath * 0.5)
	var down := _graze * (1.0 - amount)
	var nod := sin(cycle * 2.0) * 0.05 * amount * (1.0 - _run)
	var chew := sin(_time * 7.0) * 0.03 * down
	_turn(Bone.NECK, -deg_to_rad(float(g.graze_neck_deg)) * down - pitch * 0.7 + nod + breath)
	var look_round := sin(_time * 0.7) * 0.25 * (1.0 - down) * (1.0 - amount)
	_skel.set_bone_pose_rotation(
		Bone.HEAD,
		Quaternion.from_euler(
			Vector3(deg_to_rad(float(g.graze_head_deg)) * down + chew - nod, look_round, 0.0)
		)
	)
	var wag := sin(_time * 5.0) * 0.12 * (1.0 - _run)
	_skel.set_bone_pose_rotation(
		Bone.TAIL, Quaternion.from_euler(Vector3(-0.9 * _run * amount, wag, 0.0))
	)
	for i in 4:
		var p := TAU * (_phase + lerpf(WALK_PHASES[i], RUN_PHASES[i], roundf(_run)))
		# on the ground while going back, lifted while coming forward
		_turn(Bone.LEGS + i * 2, cos(p) * swing - pitch)
		_turn(Bone.LEGS + i * 2 + 1, -maxf(0.0, -sin(p)) * bend)


func _turn(bone: int, angle: float) -> void:
	_skel.set_bone_pose_rotation(bone, Quaternion(Vector3.RIGHT, angle))


static func _point(p: Array) -> Vector3:
	return Vector3(0.0, float(p[1]), -float(p[0]))


## Collects rings of skin and joins them.
class Loft:
	var st := SurfaceTool.new()
	var n := 0
	var noise := RandomNumberGenerator.new()

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		noise.seed = 5

	## A tube through `centres` with half sizes `sizes` (x across, y in the
	## plane of the tube); `bones`: per ring [bone, weight, bone, weight];
	## `tint` (up -1..1, share along) gives the colour. Its ends are closed.
	func tube(
		centres: Array[Vector3], sizes: Array[Vector2], bones: Array, sides: int, tint: Callable
	) -> void:
		var last := centres.size() - 1
		var first := n
		for r in centres.size():
			var ahead := (centres[mini(r + 1, last)] - centres[maxi(r - 1, 0)]).normalized()
			var across := Vector3.RIGHT
			if absf(ahead.x) > 0.8:
				across = Vector3.BACK
			var up := across.cross(ahead).normalized()
			across = ahead.cross(up)
			for s in sides:
				var a := TAU * s / sides
				var side := across * cos(a) * sizes[r].x + up * sin(a) * sizes[r].y
				var c: Color = tint.call(side.normalized().y, float(r) / last)
				_vertex(centres[r] + side, c, bones[r])
		for r in last:
			for s in sides:
				var a := first + r * sides + s
				var b := first + r * sides + (s + 1) % sides
				for i: int in [a, a + sides, b, b, a + sides, b + sides]:
					st.add_index(i)
		for end: int in [0, last]:
			var c: Color = tint.call(0.0, float(end) / last)
			_vertex(centres[end], c, bones[end])
			for s in sides:
				var a := first + end * sides + s
				var b := first + end * sides + (s + 1) % sides
				for i: int in [n - 1, a, b] if end == 0 else [n - 1, b, a]:
					st.add_index(i)

	func _vertex(at: Vector3, c: Color, b: Array) -> void:
		var k := noise.randf_range(0.9, 1.08)
		st.set_color(Color(c.r * k, c.g * k, c.b * k))
		st.set_bones(PackedInt32Array([int(b[0]), int(b[2]), 0, 0]))
		st.set_weights(PackedFloat32Array([float(b[1]), float(b[3]), 0.0, 0.0]))
		st.add_vertex(at)
		n += 1


static func _only(bone: int) -> Array:
	return [bone, 1.0, 0, 0.0]


static func _skin_mesh(look: Dictionary, shade: float) -> Mesh:
	var loft := Loft.new()
	var back := _tone(look.back, shade)
	var belly := _tone(look.belly, shade)
	var shank := _tone(look.leg, shade)
	var fur := func(up: float, _t: float) -> Color:
		return belly.lerp(back, smoothstep(-1.0, -0.35, up))
	_rings(loft, look.body, BODY_SIDES, fur, func(_r: int) -> Array: return _only(Bone.BODY))
	var skull := int(look.skull)
	var on_neck := func(r: int) -> Array:
		if r == 0:
			return _only(Bone.BODY)
		if r == 1:
			return [Bone.BODY, 0.4, Bone.NECK, 0.6]
		if r < skull:
			return _only(Bone.NECK)
		return [Bone.NECK, 0.5, Bone.HEAD, 0.5] if r == skull else _only(Bone.HEAD)
	_rings(loft, look.neck, NECK_SIDES, fur, on_neck)
	_legs(loft, look, back, shank)
	_ears(loft, look.ears, back)
	_eyes(loft, look.eyes)
	_tail(loft, look.tail, shade)
	if look.has("horns"):
		_horns(loft, look.horns)
	loft.st.generate_normals()
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.92
		_material.metallic_specular = 0.25
	loft.st.set_material(_material)
	return loft.st.commit()


static func _tone(html: String, shade: float) -> Color:
	var c := Color.html(html)
	return Color(c.r * shade, c.g * shade, c.b * shade)


static func _rings(
	loft: Loft, rings: Array, sides: int, tint: Callable, bones_at: Callable
) -> void:
	var centres: Array[Vector3] = []
	var sizes: Array[Vector2] = []
	var bones := []
	for r in rings.size():
		centres.append(_point(rings[r]))
		sizes.append(Vector2(float(rings[r][2]), float(rings[r][3])))
		bones.append(bones_at.call(r))
	loft.tube(centres, sizes, bones, sides, tint)


## Each leg: rings [ahead, up, half size]; from ring `joint` on it is the
## lower part.
static func _legs(loft: Loft, look: Dictionary, top: Color, shank: Color) -> void:
	for i in 4:
		var leg: Dictionary = look.front if i % 2 == 1 else look.hind
		var x := float(leg.x) * (-1.0 if i < 2 else 1.0)
		var joint := int(leg.joint)
		var upper: int = Bone.LEGS + i * 2
		var centres: Array[Vector3] = []
		var sizes: Array[Vector2] = []
		var bones := []
		for r in (leg.rings as Array).size():
			var ring: Array = leg.rings[r]
			centres.append(_point(ring) + Vector3(x, 0.0, 0.0))
			sizes.append(Vector2(float(ring[2]) * 0.75, float(ring[2])))
			if r == joint:
				bones.append([upper, 0.5, upper + 1, 0.5])
			else:
				bones.append(_only(upper if r < joint else upper + 1))
		loft.tube(
			centres,
			sizes,
			bones,
			LEG_SIDES,
			func(_up: float, t: float) -> Color: return top.lerp(shank, smoothstep(0.2, 0.7, t))
		)


## Two leaf-shaped ears that stand out from `at` [ahead, up, aside].
static func _ears(loft: Loft, e: Dictionary, colour: Color) -> void:
	for s: float in [-1.0, 1.0]:
		var root := _point(e.at) + Vector3(float(e.at[2]) * s, 0.0, 0.0)
		var way := Vector3(float(e.way[2]) * s, float(e.way[1]), -float(e.way[0])).normalized()
		var centres: Array[Vector3] = []
		var sizes: Array[Vector2] = []
		var bones := []
		for r in 5:
			var t := r / 4.0
			centres.append(root + way * float(e.length_m) * t)
			var wide := float(e.width_m) * sin(PI * minf(t * 0.75 + 0.2, 1.0))
			sizes.append(Vector2(maxf(wide, 0.002), maxf(wide * 0.22, 0.002)))
			bones.append(_only(Bone.HEAD))
		loft.tube(
			centres, sizes, bones, LEG_SIDES, func(_up: float, _t: float) -> Color: return colour
		)


static func _eyes(loft: Loft, e: Dictionary) -> void:
	for s: float in [-1.0, 1.0]:
		var at := _point(e.at) + Vector3(float(e.at[2]) * s, 0.0, 0.0)
		var r := float(e.radius_m)
		var centres: Array[Vector3] = [
			at - Vector3(0, r, 0),
			at - Vector3(0, r * 0.5, 0),
			at + Vector3(0, r * 0.5, 0),
			at + Vector3(0, r, 0)
		]
		var sizes: Array[Vector2] = [
			Vector2.ONE * 0.001, Vector2.ONE * r * 0.87, Vector2.ONE * r * 0.87, Vector2.ONE * 0.001
		]
		var bones := [_only(Bone.HEAD), _only(Bone.HEAD), _only(Bone.HEAD), _only(Bone.HEAD)]
		loft.tube(
			centres, sizes, bones, 6, func(_u: float, _t: float) -> Color: return Color("#120d0a")
		)


static func _tail(loft: Loft, t: Dictionary, shade: float) -> void:
	var colour := _tone(t.colour, shade)
	var root := _point(t.at)
	var way := _point(t.way).normalized()
	var r := float(t.radius_m)
	var centres: Array[Vector3] = []
	var sizes: Array[Vector2] = []
	var bones := []
	for k in 4:
		centres.append(root + way * float(t.length_m) * k / 3.0)
		sizes.append(Vector2.ONE * r * [0.7, 1.0, 0.8, 0.15][k])
		bones.append(_only(Bone.TAIL))
	loft.tube(centres, sizes, bones, 6, func(_u: float, _t: float) -> Color: return colour)


## Horns or tusks: each branch a list of [ahead, up, aside, radius].
static func _horns(loft: Loft, h: Dictionary) -> void:
	var colour := Color.html(h.colour)
	for s: float in [-1.0, 1.0]:
		for branch: Array in h.branches:
			var centres: Array[Vector3] = []
			var sizes: Array[Vector2] = []
			var bones := []
			for p: Array in branch:
				centres.append(_point(p) + Vector3(float(p[2]) * s, 0.0, 0.0))
				sizes.append(Vector2.ONE * float(p[3]))
				bones.append(_only(Bone.HEAD))
			loft.tube(centres, sizes, bones, 5, func(_u: float, _t: float) -> Color: return colour)
