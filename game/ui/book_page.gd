class_name BookPage
extends MeshInstance3D
## One sheet of an open book: a strip of paper that bends like a real page.
## Seen from the front it leaves the spine steeply, arches over and sinks to
## the outer edge; while it turns it lifts at the spine first and the free
## edge follows. `turn` 0 lies on the right, 1 on the left. The front picture
## is what shows while it lies on the right, the back one on the left.

## How far the free edge lags behind the spine while turning.
const LAG := 0.55
## Angle (radians) at which a resting sheet leaves the spine, and by how much
## it slopes down toward the edge.
const RISE := 1.0
const FALL := 0.2

var width := 1.0
var height := 1.4
var columns := 24
var turn := 0.0:
	set(value):
		turn = clampf(value, 0.0, 1.0)
		_build()
## Pages lying under this one, as height at the spine.
var base := 0.0


## Page of `w` by `h` with `cols` bends, showing `front` and `back`.
func setup(w: float, h: float, cols: int, front: Texture2D, back: Texture2D) -> void:
	width = w
	height = h
	columns = maxi(cols, 2)
	mesh = ArrayMesh.new()
	material_override = null
	_build()
	set_picture(0, front)
	set_picture(1, back)


## Shows `picture` on the front (0) or the back (1).
func set_picture(side: int, picture: Texture2D) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_texture = picture
	m.albedo_color = Color.WHITE if picture != null else BookUi.PAPER
	m.roughness = 0.95
	m.metallic_specular = 0.1
	set_surface_override_material(side, m)


## The sheet's outline seen along the spine: columns + 1 points (x to the
## right, y up) from the spine at the origin, each `width` / columns apart.
static func outline(turn_at: float, w: float, cols: int) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2.ZERO])
	var at := Vector2.ZERO
	var step := w / cols
	for i in cols:
		var s := (i + 0.5) / cols
		var rest := RISE * exp(-7.0 * s) - FALL * s
		var k := smoothstep(0.0, 1.0, clampf(turn_at * (1.0 + LAG) - LAG * s, 0.0, 1.0))
		var angle := lerpf(rest, PI - rest, k)
		at += Vector2(cos(angle), sin(angle)) * step
		out.append(at)
	return out


## Where the line from `from` along `way` (both in this sheet's own space) meets
## the paper, as a point of the picture that lies on top (0..1), or null.
func hit(from: Vector3, way: Vector3) -> Variant:
	var line := outline(turn, width, columns)
	var best := INF
	var out: Variant = null
	for i in columns:
		var a := line[i] + Vector2(0.0, base)
		var along := line[i + 1] - line[i]
		var flat := Vector2(way.x, way.y)
		var across := flat.cross(along)
		if is_zero_approx(across):
			continue
		var to := a - Vector2(from.x, from.y)
		var far := to.cross(along) / across
		var share := to.cross(flat) / across
		var v := (from.z + way.z * far) / height + 0.5
		if far <= 0.0 or far >= best or share < 0.0 or share > 1.0 or v < 0.0 or v > 1.0:
			continue
		best = far
		var u := (i + share) / columns
		out = Vector2(u if turn < 0.5 else 1.0 - u, v)
	return out


func _build() -> void:
	var m := mesh as ArrayMesh
	if m == null:
		return
	var kept: Array[Material] = []
	for i in m.get_surface_count():
		kept.append(get_surface_override_material(i))
	var line := outline(turn, width, columns)
	m.clear_surfaces()
	for side in 2:
		var at := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var index := PackedInt32Array()
		for i in columns + 1:
			var along := line[mini(i + 1, columns)] - line[maxi(i - 1, 0)]
			var up := Vector3(-along.y, along.x, 0.0).normalized()
			var u := float(i) / columns
			for row in 2:
				at.append(Vector3(line[i].x, base + line[i].y, (row - 0.5) * height))
				normals.append(up if side == 0 else -up)
				uvs.append(Vector2(u if side == 0 else 1.0 - u, row))
			if i < columns:
				var a := i * 2
				var quad := [a, a + 2, a + 1, a + 1, a + 2, a + 3]
				if side == 1:
					quad.reverse()
				index.append_array(PackedInt32Array(quad))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = at
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = index
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	for i in kept.size():
		set_surface_override_material(i, kept[i])
