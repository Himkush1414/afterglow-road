class_name Footing
extends RefCounted
## The rough stones under something heavy that stands upright on a slope: they
## fill the gap between its base and the falling ground, course by course,
## and only where there is a gap.

## How high one course is and about how long one of its stones (m).
const COURSE_M := 0.16
const STONE_M := 0.27
const THICK_M := 0.2
## How far the stones stand out from the piece, and reach into the ground.
const OUT_M := 0.04
const SUNK_M := 0.06
## Gaps smaller than this need no footing.
const LEAST_M := 0.03
## With more than this under its middle the piece stands on something else.
const ON_GROUND_M := 0.12
const DEEPEST_M := 1.0
const COLOURS: Array[Color] = [
	Color(0.52, 0.5, 0.46), Color(0.44, 0.43, 0.41), Color(0.6, 0.56, 0.49), Color(0.38, 0.38, 0.37)
]


## The stones for a piece of `size` at `at` (upright), or null where it needs
## none; `height_at`: Callable(x, z) -> float.
static func build(size: Vector3, at: Transform3D, height_at: Callable) -> MeshInstance3D:
	if at.origin.y - float(height_at.call(at.origin.x, at.origin.z)) > ON_GROUND_M:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(size)
	var ring := outline(size)
	var any := false
	for k in ring.size():
		var place := at * ring[k].origin
		var gap := minf(at.origin.y - float(height_at.call(place.x, place.z)), DEEPEST_M)
		if gap < LEAST_M:
			continue
		any = true
		var low := 0.0
		while low < gap + SUNK_M:
			var tall := COURSE_M * rng.randf_range(0.85, 1.15)
			var shift := STONE_M * 0.5 if int(low / COURSE_M) % 2 == 1 else 0.0
			var spot := ring[k].translated_local(Vector3(shift, -low - tall * 0.5, 0.0))
			_stone(st, spot, tall, rng)
			low += tall
	if not any:
		return null
	st.generate_normals()
	var look := MeshInstance3D.new()
	look.mesh = st.commit()
	look.material_override = _material()
	return look


## Where the stones of one course go around a piece of `size`, seen from its
## middle: x along the edge, z outward. A square piece is taken as round.
static func outline(size: Vector3) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var half := Vector2(size.x, size.z) * 0.5 + Vector2.ONE * (OUT_M - THICK_M * 0.5)
	if is_equal_approx(size.x, size.z):
		var n := ceili(TAU * half.x / STONE_M)
		for i in n:
			var turn := Basis(Vector3.UP, TAU * i / n)
			out.append(Transform3D(turn, turn.z * half.x))
		return out
	for side in 4:
		var turn := Basis(Vector3.UP, PI * 0.5 * side)
		var away := half.y if side % 2 == 0 else half.x
		var along := half.x if side % 2 == 0 else half.y
		var n := ceili(2.0 * along / STONE_M)
		for i in n:
			var x := (float(i) + 0.5) / n * 2.0 * along - along
			out.append(Transform3D(turn, turn.x * x + turn.z * away))
	return out


## A block with uneven corners and without the side that faces the ground.
static func _stone(
	st: SurfaceTool, at: Transform3D, tall: float, rng: RandomNumberGenerator
) -> void:
	var half := Vector3(STONE_M * 0.5, tall * 0.5, THICK_M * 0.5)
	var c := COLOURS[rng.randi() % COLOURS.size()] * rng.randf_range(0.88, 1.1)
	st.set_color(Color(c.r, c.g, c.b))
	st.set_smooth_group(-1)
	var p: Array[Vector3] = []
	for i in 8:
		var corner := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		var rough := Vector3(rng.randf(), rng.randf() * 0.7, rng.randf()) * 0.2
		p.append(at * (half * corner * (Vector3.ONE - rough)))
	for f: Array in [[4, 6, 7, 5], [2, 3, 7, 6], [1, 5, 7, 3], [0, 2, 6, 4]]:
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(p[f[i]])


static func _material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.92
	return mat
