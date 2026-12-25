class_name GroundLitter
extends RefCounted
## Builds what lies on the ground as small patches of triangles: half sunk
## stones, crooked twigs and curled leaves. Vertex colour as GrassBlades: R how
## much light reaches the point (low where it touches the ground), B a random
## number per piece. Numbers: the "litter" object of a ground-cover type.

## Golden angle: spreads the pieces evenly.
const TURN := 2.39996
const TWIG_SIDES := 4
const TWIG_PARTS := 3
## Faces of a stone deeper than this share of its half height are left out;
## the margin is for ground that falls away under a patch.
const BURIED := 0.05

## The corners and faces of an icosahedron (20 triangles, wound clockwise
## seen from outside, as the engine's front faces are).
## A stone at least this wide gets four times the faces.
const FINE_FROM_M := 0.12
const T := 0.8506508
const S := 0.5257311
const CORNERS: Array[Vector3] = [
	Vector3(-S, T, 0),
	Vector3(S, T, 0),
	Vector3(-S, -T, 0),
	Vector3(S, -T, 0),
	Vector3(0, -S, T),
	Vector3(0, S, T),
	Vector3(0, -S, -T),
	Vector3(0, S, -T),
	Vector3(T, 0, -S),
	Vector3(T, 0, S),
	Vector3(-T, 0, -S),
	Vector3(-T, 0, S),
]
const FACES: Array[int] = [
	0,
	5,
	11,
	0,
	1,
	5,
	0,
	7,
	1,
	0,
	10,
	7,
	0,
	11,
	10,
	1,
	9,
	5,
	5,
	4,
	11,
	11,
	2,
	10,
	10,
	6,
	7,
	7,
	8,
	1,
	3,
	4,
	9,
	3,
	2,
	4,
	3,
	6,
	2,
	3,
	8,
	6,
	3,
	9,
	8,
	4,
	5,
	9,
	2,
	11,
	4,
	6,
	10,
	2,
	8,
	7,
	6,
	9,
	1,
	8
]


## A patch for `cfg`: `kind` (stones, sticks or leaves), `count` pieces of
## size_m [low, high] (a stone's width, a twig's or leaf's length), `thick`
## (height of a stone, width of a twig or leaf, as a share of that) and
## spread_m, the radius they lie in. The same `seed_value` gives the same patch.
static func mesh(cfg: Dictionary, seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sizes: Array = cfg.size_m
	var start := rng.randf() * TAU
	for i in int(cfg.count):
		var away := sqrt(rng.randf()) * float(cfg.spread_m)
		var at := Vector3(away, 0.0, 0.0).rotated(Vector3.UP, start + i * TURN)
		# Many small ones, few big ones.
		var size := lerpf(float(sizes[0]), float(sizes[1]), pow(rng.randf(), 2.0))
		var yaw := rng.randf() * TAU
		match String(cfg.kind):
			"stones":
				_stone(st, at, size, float(cfg.thick), yaw, rng)
			"sticks":
				_twig(st, at, size, float(cfg.thick) * size, yaw, rng)
			"leaves":
				_leaf(st, at, size, float(cfg.thick) * size, yaw, rng)
	st.index()
	return st.commit()


static func _vertex(
	st: SurfaceTool, p: Vector3, normal: Vector3, light: float, shade: float
) -> void:
	st.set_color(Color(light, 0.0, shade))
	st.set_normal(normal)
	st.set_uv(Vector2(0.5, 0.5))
	st.add_vertex(p)


## A lump `size` wide with a third of its height in the ground.
static func _stone(
	st: SurfaceTool, at: Vector3, size: float, flat: float, yaw: float, rng: RandomNumberGenerator
) -> void:
	var shade := rng.randf()
	var half := Vector3(size, size * flat, size * rng.randf_range(0.6, 0.95)) * 0.5
	var tilt := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
	var corners := CORNERS.duplicate()
	var faces := FACES.duplicate()
	if size >= FINE_FROM_M:
		faces = _split(corners, faces)
	# A few broad dents and bumps, so that no two stones are the same lump.
	var bumps: Array[Vector4] = []
	for k in 6:
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		bumps.append(Vector4(way.x, way.y, way.z, rng.randf_range(-0.3, 0.22)))
	var points: Array[Vector3] = []
	for c: Vector3 in corners:
		var swell := rng.randf_range(0.96, 1.04)
		for b in bumps:
			swell += b.w * pow(maxf(c.dot(Vector3(b.x, b.y, b.z)), 0.0), 3.0)
		points.append(tilt * (c * half * swell))
	var normals: Array[Vector3] = []
	for k in points.size():
		normals.append(Vector3.ZERO)
	for f in range(0, faces.size(), 3):
		var a := points[faces[f]]
		var face := (points[faces[f + 2]] - a).cross(points[faces[f + 1]] - a)
		for k in 3:
			normals[faces[f + k]] += face
	var lift := half.y * 0.35
	for f in range(0, faces.size(), 3):
		var top := maxf(maxf(points[faces[f]].y, points[faces[f + 1]].y), points[faces[f + 2]].y)
		if top + lift < -BURIED * half.y:
			continue  # always in the ground
		for k: int in faces.slice(f, f + 3):
			var light := clampf(0.3 + 0.6 * points[k].y / half.y, 0.0, 1.0)
			_vertex(st, at + points[k] + Vector3.UP * lift, normals[k].normalized(), light, shade)


## Splits every face into four; the new corners join `corners`.
static func _split(corners: Array[Vector3], faces: Array[int]) -> Array[int]:
	var out: Array[int] = []
	var made := {}
	for f in range(0, faces.size(), 3):
		var mid: Array[int] = []
		for k in 3:
			var a := faces[f + k]
			var b := faces[f + (k + 1) % 3]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if not made.has(key):
				made[key] = corners.size()
				corners.append((corners[a] + corners[b]).normalized())
			mid.append(made[key])
		out.append_array([faces[f], mid[0], mid[2], faces[f + 1], mid[1], mid[0]])
		out.append_array([faces[f + 2], mid[2], mid[1], mid[0], mid[1], mid[2]])
	return out


## A crooked twig that lies on the ground, with a side shoot.
static func _twig(
	st: SurfaceTool,
	at: Vector3,
	length: float,
	width: float,
	yaw: float,
	rng: RandomNumberGenerator
) -> void:
	var shade := rng.randf()
	var along := Vector3.RIGHT.rotated(Vector3.UP, yaw)
	var from := at - along * length * 0.5 + Vector3.UP * width * 0.35
	var line: Array[Vector3] = [from]
	for k in TWIG_PARTS:
		along = along.rotated(Vector3.UP, rng.randf_range(-0.4, 0.4))
		var rise := Vector3.UP * rng.randf_range(-0.2, 0.9) * width
		line.append(line[k] + along * length / TWIG_PARTS + rise)
	tube(st, line, width * 0.5, shade, 0.75, true)
	var side := along.rotated(Vector3.UP, 0.9 if rng.randf() < 0.5 else -0.9)
	var fork := line[TWIG_PARTS - 1]
	tube(
		st, [fork, fork + side * length * 0.28 + Vector3.UP * width], width * 0.3, shade, 0.75, true
	)


## A tube along `line` that gets thinner by `taper` (0..1) towards its end;
## one that `lies` on the ground has no underside.
static func tube(
	st: SurfaceTool, line: Array[Vector3], radius: float, shade: float, taper := 0.75, lies := false
) -> void:
	var last := line.size() - 1
	for k in last:
		var dir := (line[k + 1] - line[k]).normalized()
		var side := Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
		var u := dir.cross(side).normalized()
		var r0 := radius * (1.0 - taper * k / last)
		var r1 := radius * (1.0 - taper * (k + 1) / last)
		for s in TWIG_SIDES:
			var a := u.rotated(dir, TAU * s / TWIG_SIDES)
			var b := u.rotated(dir, TAU * (s + 1) / TWIG_SIDES)
			if lies and a.y + b.y < -0.1:
				continue
			var low := [line[k] + a * r0, line[k] + b * r0]
			var high := [line[k + 1] + a * r1, line[k + 1] + b * r1]
			for corner: Array in [
				[low[0], a], [high[0], a], [high[1], b], [low[0], a], [high[1], b], [low[1], b]
			]:
				_vertex(
					st, corner[0], corner[1], clampf(0.55 + 0.45 * corner[1].y, 0.1, 1.0), shade
				)


## A dead leaf: broadest before its middle, pointed, folded along the midrib,
## its tip and its edges curled up, each a little lopsided.
static func _leaf(
	st: SurfaceTool,
	at: Vector3,
	length: float,
	width: float,
	yaw: float,
	rng: RandomNumberGenerator
) -> void:
	var shade := rng.randf()
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, rng.randf_range(-0.35, 0.35))
	var curl := length * rng.randf_range(0.05, 0.3)
	var from := at + Vector3.UP * width * 0.25
	var bend := width * rng.randf_range(-0.2, 0.2)
	var stem := from + turn * Vector3(-length * 0.5, 0.0, 0.0)
	var rib := from + turn * Vector3(0.0, 0.0, bend)
	var tip := from + turn * Vector3(length * 0.5, curl, bend * 0.5)
	for s: float in [-1.0, 1.0]:
		var half := s * width * rng.randf_range(0.42, 0.55)
		var lift := width * rng.randf_range(0.1, 0.4)
		var near := from + turn * Vector3(-length * 0.27, lift, half * 0.92)
		var far := from + turn * Vector3(length * 0.16, lift + curl * 0.35, half * 0.8 + bend)
		for face: Array[Vector3] in [
			[stem, rib, near] as Array[Vector3],
			[near, rib, far] as Array[Vector3],
			[far, rib, tip] as Array[Vector3]
		]:
			if s < 0.0:
				face.reverse()
			var normal := (face[2] - face[0]).cross(face[1] - face[0]).normalized()
			for p in face:
				_vertex(st, p, normal, 0.6 if p == stem or p == rib else 1.0, shade)
