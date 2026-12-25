class_name LilyField
extends Node3D
## Water lilies in the shallows of the lakes: groups of leaves, some with a
## flower, in patches where noise puts them and the water is DEPTH_M deep.
## Cells near the eye are made one per frame, the same every time, and freed
## behind it; a cell is one MultiMesh per variant.

const SHADER := "res://shaders/lily.gdshader"
const CELL_M := 32.0
## One group at most per square of this side, and where in the noise they start.
const STEP_M := 1.9
const PATCH_M := 34.0
const PATCH_FROM := 0.18
const DEPTH_M := Vector2(0.35, 1.9)
const LIFT_M := 0.015
const VARIANTS := 4
const LEAVES := Vector2i(6, 11)
const LEAF_SIDES := 12
const LEAF_M := Vector2(0.11, 0.24)
const GROUP_M := 0.85
const LEAF_COLOURS: Array[Color] = [
	Color("2f4a1c"), Color("3a5622"), Color("465d27"), Color("56592a")
]
const PETAL := Color("efe6e0")
const PETAL_FOOT := Color("e0a9b4")
const HEART := Color("e2b23a")

## Drawn and kept up to here (m).
var range_m := 130.0

var _world: WorldData
var _water: Water
var _noise := FastNoiseLite.new()
var _meshes: Array[Mesh] = []
## Cell -> holder.
var _cells := {}
var _waiting: Array[Vector2i] = []
var _here := Vector2i(1 << 30, 0)


static func create(world: WorldData, water: Water) -> LilyField:
	var field := LilyField.new()
	field.name = "LilyField"
	field.setup(world, water)
	return field


func setup(world: WorldData, water: Water) -> void:
	_world = world
	_water = water
	_noise.seed = 6151
	_noise.frequency = 1.0 / PATCH_M
	_noise.fractal_octaves = 2
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if Quality.preset_id.begins_with("phone"):
		range_m = 60.0
	for v in VARIANTS:
		_meshes.append(group_mesh(v))


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null and _world != null:
		update(cam.global_position)


## Makes one waiting cell around `eye` and frees those out of reach.
func update(eye: Vector3) -> void:
	var m := _world.world_to_map(eye)
	var here := Vector2i(floori(m.x / CELL_M), floori(m.z / CELL_M))
	if here != _here:
		_here = here
		var reach := ceili(range_m / CELL_M)
		_waiting.clear()
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var c := here + Vector2i(dx, dz)
				if not _cells.has(c) and not lakes_at(c).is_empty():
					_waiting.append(c)
		_waiting.sort_custom(
			func(a: Vector2i, b: Vector2i) -> bool:
				return (a - here).length_squared() < (b - here).length_squared()
		)
		for c: Vector2i in _cells.keys():
			if maxi(absi(c.x - here.x), absi(c.y - here.y)) > reach + 1:
				(_cells[c] as Node).queue_free()
				_cells.erase(c)
	if not _waiting.is_empty():
		var c: Vector2i = _waiting.pop_front()
		_cells[c] = _build(c)
		add_child(_cells[c])


## The lakes whose box reaches into `cell`.
func lakes_at(cell: Vector2i) -> Array[Dictionary]:
	var box := Rect2(Vector2(cell) * CELL_M, Vector2.ONE * CELL_M)
	return _water.lakes().filter(
		func(lake: Dictionary) -> bool: return _box_of(lake.polygon).intersects(box)
	)


static func _box_of(polygon: PackedVector2Array) -> Rect2:
	var out := Rect2(polygon[0], Vector2.ZERO)
	for p in polygon:
		out = out.expand(p)
	return out


## The groups of `cell`: [engine transform, variant], always the same.
func places(cell: Vector2i) -> Array:
	var out := []
	var rng := Rng.for_key(hash([cell.x, cell.y, "lilies"]))
	var side := floori(CELL_M / STEP_M)
	for lake in lakes_at(cell):
		for i in side * side:
			# always the same number of draws, so one group never moves another
			var x := (cell.x + (i % side + rng.randf()) / side) * CELL_M
			var z := (cell.y + (floorf(i / float(side)) + rng.randf()) / side) * CELL_M
			var turn := rng.randf() * TAU
			var size := rng.randf_range(0.8, 1.3)
			var variant := rng.randi() % VARIANTS
			if _noise.get_noise_2d(x, z) < PATCH_FROM + 0.25 * rng.randf():
				continue
			var at := _world.map_to_world(Vector3(x, float(lake.level) + LIFT_M, z))
			var depth := float(lake.level) - _world.height_at(at.x, at.z)
			if depth < DEPTH_M.x or depth > DEPTH_M.y:
				continue
			if Geometry2D.is_point_in_polygon(Vector2(x, z), lake.polygon):
				out.append(
					[Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), at), variant]
				)
	return out


func _build(cell: Vector2i) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Lilies_%d_%d" % [cell.x, cell.y]
	var all := places(cell)
	if all.is_empty():
		return holder
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("wave_m", _water.wave_m((all[0][0] as Transform3D).origin))
	for v in VARIANTS:
		var mine := all.filter(func(p: Array) -> bool: return p[1] == v)
		if mine.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[v]
		mm.instance_count = mine.size()
		for i in mine.size():
			mm.set_instance_transform(i, mine[i][0])
		var draw := MultiMeshInstance3D.new()
		draw.multimesh = mm
		draw.material_override = mat
		draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		draw.visibility_range_end = range_m
		holder.add_child(draw)
	return holder


## A group of leaves within GROUP_M; every second variant has a flower.
static func group_mesh(variant: int) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6151 + variant
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaves: Array[Vector3] = []  # x, z, radius
	for i in rng.randi_range(LEAVES.x, LEAVES.y) * 3:
		var a := rng.randf() * TAU
		var far := sqrt(rng.randf()) * GROUP_M
		var r := rng.randf_range(LEAF_M.x, LEAF_M.y)
		var p := Vector3(cos(a) * far, sin(a) * far, r)
		var crowded := leaves.any(
			func(o: Vector3) -> bool:
				return Vector2(o.x - p.x, o.y - p.y).length() < 0.8 * (o.z + p.z)
		)
		if not crowded and leaves.size() < LEAVES.y:
			leaves.append(p)
	for i in leaves.size():
		_leaf(st, leaves[i], rng, i)
	if variant % 2 == 0:
		var a := rng.randf() * TAU
		_flower(st, Vector3(cos(a), 0.0, sin(a)) * GROUP_M * 0.35, rng)
	st.generate_normals()
	return st.commit()


## A round leaf with a slit to its middle, its edge a little up.
static func _leaf(st: SurfaceTool, leaf: Vector3, rng: RandomNumberGenerator, order: int) -> void:
	var colour := LEAF_COLOURS[rng.randi() % LEAF_COLOURS.size()]
	var turn := rng.randf() * TAU
	var middle := Vector3(leaf.x, 0.002 * order, leaf.y)
	var rim := func(k: int) -> Vector3:
		var share := float(k) / LEAF_SIDES
		var a := turn + 0.2 + share * (TAU - 0.4)
		var r := leaf.z * (1.0 + 0.05 * sin(a * 5.0 + turn))
		return middle + Vector3(cos(a) * r, 0.006 + 0.008 * absf(sin(a * 1.5 + turn)), sin(a) * r)
	for k in LEAF_SIDES:
		for v: Array in [[middle, 0.0, k], [rim.call(k), 1.0, k], [rim.call(k + 1), 1.0, k + 1]]:
			st.set_color(Color(colour, 1.0).srgb_to_linear())
			st.set_uv(Vector2(v[1], float(v[2]) / LEAF_SIDES))
			st.add_vertex(v[0])


## An open flower: two rings of pointed petals round a yellow heart.
static func _flower(st: SurfaceTool, at: Vector3, rng: RandomNumberGenerator) -> void:
	var turn := rng.randf() * TAU
	for ring in 2:
		var count := 9 - 2 * ring
		var far := 0.105 - 0.035 * ring
		var up := 0.045 + 0.035 * ring
		for k in count:
			var a := turn + TAU * (k + 0.5 * ring) / count
			var out := Vector3(cos(a), 0.0, sin(a))
			var side := Vector3(-out.z, 0.0, out.x) * 0.026
			var foot := at + out * 0.015 + Vector3.UP * 0.02
			var belly := at + out * far * 0.6 + Vector3.UP * up * 0.7
			var tip := at + out * far + Vector3.UP * up
			_petal(st, [foot, belly - side, belly + side], [PETAL_FOOT, PETAL, PETAL])
			_petal(st, [belly + side, belly - side, tip], [PETAL, PETAL, PETAL])
	for k in 6:
		var a := TAU * k / 6.0
		var b := TAU * (k + 1) / 6.0
		var top := at + Vector3.UP * 0.055
		var p := top + Vector3(cos(a), -0.6, sin(a)) * 0.022
		var q := top + Vector3(cos(b), -0.6, sin(b)) * 0.022
		_petal(st, [top, p, q], [HEART, HEART, HEART])


static func _petal(st: SurfaceTool, points: Array, colours: Array) -> void:
	for i in 3:
		st.set_color(Color(colours[i], 0.0).srgb_to_linear())
		st.set_uv(Vector2.ZERO)
		st.add_vertex(points[i])
