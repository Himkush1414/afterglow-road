class_name Water
extends Node3D
## Water bodies of the world (05 §7) from water.json: the sea (surface at sea
## level wherever the ground is below it), lakes (polygon and level) and
## rivers and streams (centre line with a level and width per point).
## Queries take engine coordinates; the file uses map coordinates. A river is
## drawn over its banks (`bank_m` of the "water" tuning) and fades out over the
## outer half of them; the queries count it as far as the middle of that fade.

## A river this near to the level of a lake it runs into is part of the lake.
const SAME_LEVEL_M := 0.02
## So far below the surface of its bed one is under a river that is held up.
const UNDER_BED_M := 0.5
const SEA := &"sea"
const LAKE := &"lake"
## Size of the lookup cells for river segments, metres.
const CELL_M := 64.0
const SHADER := "res://shaders/water.gdshader"
## A lake this wide has slow waves as high as the sea's.
const FULL_WAVES_M := 1500.0
## Share of the wave amplitude at the shader's wind of 1.
const WAVE_SHARE := 0.5
const SHADER_DESKTOP := "res://shaders/water_desktop.gdshader"
## Sea near grid (05 §7): QUADS x QUADS over GRID_M, snapped to the camera,
## and a ring around it out to FAR_M.
const SEA_GRID_M := 512.0
const SEA_GRID_QUADS := 64
const SEA_FAR_M := 60000.0
## River ribbons are cut into one mesh per region of REGION_M.
const REGION_M := 512.0
## Optional numbers of the "water" tuning that go to the shader as they are.
const LOOK_KEYS: Array[String] = [
	"bank_m",
	"shore_fade_m",
	"ripple_strength",
	"foam_amount",
	"flow_period_s",
	"ripple_range_m",
	"sky_mirror"
]
## Share of the banks that counts as water.
const BANK_SHARE := 0.75
## Height of the trees on a shore, for how far up the water mirrors them.
const BANK_TREES_M := 16.0
## Points either side used to smooth a river's grade for its flow speed.
const GRADE_SMOOTH := 2
## A lower step is only a ripple in the surface.
const FALL_DROP_M := 0.6
## A lake's edge this far over the ground hangs in the air; it is drawn back
## towards a point this far inside.
const HANG_M := 1.3
const HANG_BACK_M := 24.0
## A river that meets a lake fades out over this way behind the shore, if
## their levels are this near each other. There its ribbon is a grid as fine as
## MOUTH_CELL_M, or a wide one would fade along slanted lines.
const MOUTH_M := 10.0
const MOUTH_CELL_M := 3.0
const MOUTH_LEVEL_M := 0.3

var errors: PackedStringArray = []
var sea_level := 0.0

## Built surfaces: the sea node (moves with the camera), lake and river meshes.
var sea: Node3D
var lake_meshes: Array[MeshInstance3D] = []
var river_meshes: Array[MeshInstance3D] = []
## Where streams fall: [{at (engine position at the crest), dir, drop_m,
## width_m}].
var falls: Array[Dictionary] = []
## The hollow places under the land, or null: no lake above reaches into them.
var caves: Caves

var _world: WorldData
var _lakes: Array[Dictionary] = []
var _rivers: Array[Dictionary] = []
## Vector2i cell -> Array of [river index, segment index]
var _cells := {}
## How far a river reaches beyond half its width, metres.
var _bank_reach := 0.0


## Reads water.json of the loaded `world`. Returns false and fills `errors`
## when it is missing, changed or malformed.
func setup(world: WorldData) -> bool:
	errors.clear()
	_world = world
	_lakes.clear()
	_rivers.clear()
	falls.clear()
	_cells.clear()
	_bank_reach = float(ContentDB.tuning("water").get("bank_m", 0.0)) * BANK_SHARE
	var text := world.read_text("water.json")
	if text == "":
		errors.append_array(world.errors)
		return false
	var doc: Variant = JSON.parse_string(text)
	if not doc is Dictionary:
		errors.append("water.json: not a JSON object")
		return false
	sea_level = float(doc.get("sea_level_y", 0.0))
	for lake: Dictionary in doc.get("lakes", []):
		var poly := PackedVector2Array()
		for p: Array in lake.polygon:
			poly.append(Vector2(p[0], p[1]))
		poly = held_outline(poly, float(lake.level), _map_height)
		_lakes.append({"id": StringName(lake.id), "level": float(lake.level), "polygon": poly})
	for river: Dictionary in doc.get("rivers", []):
		var centre := PackedVector2Array()
		for p: Array in river.centre:
			centre.append(Vector2(p[0], p[1]))
		var level := PackedFloat32Array(river.level)
		var width := PackedFloat32Array(river.width)
		if level.size() != centre.size() or width.size() != centre.size() or centre.size() < 2:
			errors.append(
				"water.json: river %s needs matching point, level and width lists" % river.id
			)
			return false
		_rivers.append(
			{
				"id": StringName(river.id),
				"kind": StringName(river.kind),
				"centre": centre,
				"level": level,
				"width": width,
				"held_m": float(river.get("held_m", 0.0))
			}
		)
		_index_river(_rivers.size() - 1)
		for f: Dictionary in river.get("falls", []):
			var at := _world.map_to_world(Vector3(float(f.x), 0.0, float(f.z)))
			at.y = float(f.top)
			falls.append(
				{
					"at": at,
					"dir": Vector2(float(f.dir[0]), float(f.dir[1])),
					"drop_m": float(f.top) - float(f.bottom),
					"width_m": float(f.width),
					"free": bool(f.get("free", false))
				}
			)
	return true


## Outline of a lake at `level` without the parts that hang in the air: where
## the ground under its edge lies much lower (a ledge the water leaves over),
## the edge is drawn back to the crest. `ground`: height at map x, z.
static func held_outline(
	poly: PackedVector2Array, level: float, ground: Callable
) -> PackedVector2Array:
	var n := poly.size()
	var hangs: Array[bool] = []
	for p in poly:
		hangs.append(float(ground.call(p.x, p.y)) < level - HANG_M)
	if not hangs.has(true):
		return poly
	var inside := 1.0 if Geometry2D.is_polygon_clockwise(poly) else -1.0
	var first := hangs.find(false)
	if first < 0:
		return poly
	var out := PackedVector2Array()
	var i := first
	while i < first + n:
		out.append(poly[i % n])
		var end := i + 1
		while end < first + n and hangs[end % n]:
			end += 1
		if end > i + 1:  # what hangs between two places that hold moves towards one point inside
			var a := poly[i % n]
			var b := poly[end % n]
			var to := (a + b) * 0.5 + (b - a).orthogonal().normalized() * inside * HANG_BACK_M
			for k in range(i, end):
				var p := poly[k % n]
				var q := poly[(k + 1) % n]
				var parts := ceili(p.distance_to(q))
				for t in range(1 if k == i else 0, parts):
					out.append(_crest_towards(p.lerp(q, float(t) / parts), to, level, ground))
		i = end
	return out if not Geometry2D.triangulate_polygon(out).is_empty() else poly


## The first place from `from` towards `to` where the ground holds the water.
static func _crest_towards(from: Vector2, to: Vector2, level: float, ground: Callable) -> Vector2:
	var steps := ceili(from.distance_to(to) * 2.0)
	for k in steps:
		var at := from.lerp(to, float(k) / steps)
		if float(ground.call(at.x, at.y)) >= level - HANG_M:
			return at
	return from


func _map_height(x: float, z: float) -> float:
	var p := _world.map_to_world(Vector3(x, 0.0, z))
	return _world.height_at(p.x, p.z)


## Builds the sea, lake and river surfaces. `ground` is the terrain height
## texture (RG8 codes), used by the shader for the water depth.
func build(ground: Texture2D) -> void:
	for n in get_children():
		n.free()
	lake_meshes.clear()
	river_meshes.clear()
	var cfg := ContentDB.tuning("water")
	var still := _material(ground, cfg, false)
	var flowing := _material(ground, cfg, true)
	sea = Node3D.new()
	sea.name = "Sea"
	add_child(sea)
	var grid := PlaneMesh.new()
	grid.size = Vector2(SEA_GRID_M, SEA_GRID_M)
	grid.subdivide_width = SEA_GRID_QUADS - 1
	grid.subdivide_depth = SEA_GRID_QUADS - 1
	var open := still.duplicate() as ShaderMaterial
	open.set_shader_parameter("bank_mirror", 0.0)  # no banks at sea
	sea.add_child(_mesh_node(grid, open))
	sea.add_child(_mesh_node(_ring_mesh(SEA_GRID_M * 0.5, SEA_FAR_M), open))
	sea.position.y = sea_level
	for lake in _lakes:
		var m := still.duplicate() as ShaderMaterial
		var most: float = still.get_shader_parameter("bank_mirror")
		m.set_shader_parameter("bank_mirror", minf(most, bank_rise(lake.polygon)))
		m.set_shader_parameter("wave_amplitude_m", _wave_amplitude() * wave_share(lake.polygon))
		m.render_priority = -1  # first: rivers fade out over it, and spray hangs before it
		var node := _mesh_node(_lake_mesh(lake), m)
		add_child(node)
		lake_meshes.append(node)
	var speeds := _flow_speeds(
		float(cfg.get("flow_min_mps", 0.0)), float(cfg.get("flow_max_mps", 0.0))
	)
	for i in _rivers.size():
		for piece in _river_pieces(i, speeds[i], float(cfg.get("bank_m", 0.0))):
			var node := _mesh_node(piece, flowing)
			add_child(node)
			river_meshes.append(node)
	Falls.add_to(self, self, _world.height_at)
	if uses_desktop_path():
		add_child(Dive.new(self))


## Slow waves need room to grow: their share of the full height on a lake.
static func wave_share(polygon: PackedVector2Array) -> float:
	return clampf(_narrowest(polygon) / FULL_WAVES_M, 0.0, 1.0)


static func _wave_amplitude() -> float:
	return float(ContentDB.tuning("water").get("wave_amplitude_m", 0.0))


## Rise of the ray from the middle of a lake to the tops of the trees on its
## nearest shores: lower down the water mirrors the banks. The wider the
## lake, the less of it does.
static func bank_rise(polygon: PackedVector2Array) -> float:
	return BANK_TREES_M / maxf(_narrowest(polygon) * 0.5, BANK_TREES_M)


static func _narrowest(polygon: PackedVector2Array) -> float:
	var box := Rect2(polygon[0], Vector2.ZERO)
	for p in polygon:
		box = box.expand(p)
	return minf(box.size.x, box.size.y)


## The water level around lakes and rivers for the ground shader (WaterLevels).
func levels_image() -> Image:
	var low := _world.height_of_code(0)
	var step := _world.height_of_code(1) - low
	return WaterLevels.bake(
		int(round(_world.size_m / WaterLevels.CELL_M)),
		_on_grid(_lakes, "polygon"),
		_on_grid(_rivers.filter(func(r: Dictionary) -> bool: return r.held_m <= 0.0), "centre"),
		float(ContentDB.tuning("water").get("bank_m", 0.0)),
		func(level: float) -> int: return clampi(roundi((level - low) / step), 0, 65535)
	)


## `bodies` with the points of `key` in grid coordinates.
func _on_grid(bodies: Array[Dictionary], key: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b in bodies:
		var moved := b.duplicate()
		var by := Vector2.ONE * -_world.corner_m
		moved[key] = Transform2D(0.0, by) * (b[key] as PackedVector2Array)
		out.append(moved)
	return out


## Keeps the sea grid under the camera, snapped to its quads.
func follow(cam_pos: Vector3) -> void:
	if sea == null:
		return
	var step := SEA_GRID_M / SEA_GRID_QUADS
	sea.position = Vector3(snappedf(cam_pos.x, step), sea_level, snappedf(cam_pos.z, step))


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		follow(cam.global_position)


func lakes() -> Array[Dictionary]:
	return _lakes


func rivers() -> Array[Dictionary]:
	return _rivers


## Water surface height at engine `pos`, or -INF when there is no water above
## the ground there.
func surface_y(pos: Vector3) -> float:
	return _query(pos)[0]


## Water depth above the ground at `pos` (0 when dry).
func depth_at(pos: Vector3) -> float:
	var q := _query(pos)
	if q[0] == -INF:
		return 0.0
	return minf(q[0] - _world.height_at(pos.x, pos.z), q[2])


## Kind of water at `pos`: &"sea", &"lake", a river's kind (&"river",
## &"stream"), or &"" when dry.
func kind_at(pos: Vector3) -> StringName:
	return _query(pos)[1]


## How far the drawn surface goes up and down at `pos` (m, half the height of
## its waves): still water has slow waves on desktops. For what floats on it.
func wave_m(pos: Vector3) -> float:
	var kind := kind_at(pos)
	if not uses_desktop_path() or not kind in [LAKE, SEA]:
		return 0.0
	var share := WAVE_SHARE
	if kind == LAKE:
		var m := _world.world_to_map(pos)
		for lake in _lakes:
			if Geometry2D.is_point_in_polygon(Vector2(m.x, m.z), lake.polygon):
				share *= wave_share(lake.polygon)
				break
	return _wave_amplitude() * share


## [surface, kind, most depth]: rivers first (their ribbon), then lakes, then
## the sea. A river that begins or ends in a lake at the lake's own level is
## lake there.
func _query(pos: Vector3) -> Array:
	if caves != null and caves.holds(pos):
		return [-INF, &"", 0.0]
	var m3 := _world.world_to_map(pos)
	var m := Vector2(m3.x, m3.z)
	var bed := _world.height_at(pos.x, pos.z)
	var surface := -INF
	var kind := &""
	var most := INF
	var river := _river_at(m, pos.y)
	if not river.is_empty():
		surface = river[0]
		kind = river[1]
		most = river[2]
	for lake in _lakes:
		if not river.is_empty() and absf(surface - float(lake.level)) > SAME_LEVEL_M:
			continue
		if Geometry2D.is_point_in_polygon(m, lake.polygon):
			surface = lake.level
			kind = LAKE
			most = INF
			break
	if kind == &"" and bed < sea_level:
		surface = sea_level
		kind = SEA
	if surface <= bed:
		return [-INF, &"", 0.0]
	return [surface, kind, most]


## [level, kind, most depth] of the nearest river segment whose ribbon holds
## map point `m`, or []. A river with "held_m" runs on a built bed that many
## metres below its surface: whoever is at height `y` under that is not in it.
func _river_at(m: Vector2, y: float) -> Array:
	var key := Vector2i(floori(m.x / CELL_M), floori(m.y / CELL_M))
	var best := INF
	var out := []
	for hit: Array in _cells.get(key, []):
		var r: Dictionary = _rivers[hit[0]]
		var i: int = hit[1]
		var a: Vector2 = r.centre[i]
		var b: Vector2 = r.centre[i + 1]
		var ab := b - a
		var t := clampf((m - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var d := m.distance_to(a + ab * t)
		var half := lerpf(r.width[i], r.width[i + 1], t) * 0.5 + _bank_reach
		if d > half or d >= best:
			continue
		var level := lerpf(r.level[i], r.level[i + 1], t)
		var held: float = r.held_m
		if held > 0.0 and y < level - held - UNDER_BED_M:
			continue
		best = d
		out = [level, r.kind, held if held > 0.0 else INF]
	return out


func _index_river(index: int) -> void:
	var r: Dictionary = _rivers[index]
	var centre: PackedVector2Array = r.centre
	for i in centre.size() - 1:
		var half := maxf(r.width[i], r.width[i + 1]) * 0.5 + _bank_reach
		var lo := Vector2(minf(centre[i].x, centre[i + 1].x), minf(centre[i].y, centre[i + 1].y))
		var hi := Vector2(maxf(centre[i].x, centre[i + 1].x), maxf(centre[i].y, centre[i + 1].y))
		lo -= Vector2(half, half)
		hi += Vector2(half, half)
		for cz in range(floori(lo.y / CELL_M), floori(hi.y / CELL_M) + 1):
			for cx in range(floori(lo.x / CELL_M), floori(hi.x / CELL_M) + 1):
				var key := Vector2i(cx, cz)
				if not _cells.has(key):
					_cells[key] = []
				_cells[key].append([index, i])


## Desktop path (refraction, waves): not on the Mobile renderer, and only
## when the applied quality preset allows refraction.
static func uses_desktop_path() -> bool:
	if RenderingServer.get_current_rendering_method() == "mobile":
		return false
	var refraction: Variant = Quality.value("water_refraction")
	return refraction == null or bool(refraction)


func _material(ground: Texture2D, cfg: Dictionary, flowing: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_DESKTOP if uses_desktop_path() else SHADER)
	m.set_shader_parameter("ground_tex", ground)
	m.set_shader_parameter("origin_offset", _world.grid_offset_m)
	m.set_shader_parameter("sample_m", _world.sample_m)
	m.set_shader_parameter("height_scale", _world.height_of_code(1) - _world.height_of_code(0))
	m.set_shader_parameter("height_offset", -_world.height_of_code(0))
	for key: String in ["deep_color", "foam_color"]:
		var c: Array = cfg.get(key, [0.5, 0.5, 0.5])
		m.set_shader_parameter(key, Color(c[0], c[1], c[2]))
	for key: String in ["foam_m", "normal_tile_m"]:
		m.set_shader_parameter(key, float(cfg.get(key, 1.0)))
	m.set_shader_parameter("roughness_value", float(cfg.get("roughness", 0.1)))
	for key: String in LOOK_KEYS:
		if cfg.has(key):
			m.set_shader_parameter(key, float(cfg[key]))
	if cfg.has("absorption"):
		var a: Array = cfg.absorption
		m.set_shader_parameter("absorption", Vector3(a[0], a[1], a[2]))
	var mirror: Array = cfg.get("bank_mirror", [0.0, 0.0])
	m.set_shader_parameter("bank_mirror", float(mirror[0 if flowing else 1]))
	m.set_shader_parameter("flowing", flowing)
	m.set_shader_parameter("wave_amplitude_m", float(cfg.get("wave_amplitude_m", 0.0)))
	m.set_shader_parameter("wave_range_m", float(cfg.get("wave_range_m", 0.0)))
	m.set_shader_parameter("normal_a", _normal_texture(1))
	m.set_shader_parameter("normal_b", _normal_texture(2))
	return m


static func _normal_texture(seed_value: int) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.02
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = true
	tex.generate_mipmaps = true
	tex.width = 256
	tex.height = 256
	return tex


static func _mesh_node(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## A flat square ring between half-sizes `inner` and `outer`.
static func _ring_mesh(inner: float, outer: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for k in 4:
		var a: Vector2 = corners[k]
		var b: Vector2 = corners[(k + 1) % 4]
		var ai := Vector3(a.x * inner, 0.0, a.y * inner)
		var bi := Vector3(b.x * inner, 0.0, b.y * inner)
		var ao := Vector3(a.x * outer, 0.0, a.y * outer)
		var bo := Vector3(b.x * outer, 0.0, b.y * outer)
		for v: Vector3 in [ai, ao, bo, ai, bo, bi]:
			st.add_vertex(v)
	return st.commit()


func _lake_mesh(lake: Dictionary) -> ArrayMesh:
	var poly: PackedVector2Array = lake.polygon
	var tris := Geometry2D.triangulate_polygon(poly)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in tris:
		var p := _world.map_to_world(Vector3(poly[i].x, 0.0, poly[i].y))
		st.add_vertex(Vector3(p.x, lake.level, p.z))
	return st.commit()


## Flow speed per river point: the smoothed level drop per metre, mapped
## linearly from the gentlest to the steepest grade of all rivers onto
## [lo, hi] m/s.
func _flow_speeds(lo: float, hi: float) -> Array[PackedFloat32Array]:
	var grades: Array[PackedFloat32Array] = []
	var g_lo := INF
	var g_hi := -INF
	for r in _rivers:
		var c: PackedVector2Array = r.centre
		var level: PackedFloat32Array = r.level
		var g := PackedFloat32Array()
		g.resize(c.size())
		for i in c.size():
			var a := maxi(i - GRADE_SMOOTH, 0)
			var b := mini(i + GRADE_SMOOTH, c.size() - 1)
			var run := 0.0
			for k in range(a, b):
				run += c[k].distance_to(c[k + 1])
			g[i] = maxf(level[a] - level[b], 0.0) / maxf(run, 1e-6)
			g_lo = minf(g_lo, g[i])
			g_hi = maxf(g_hi, g[i])
		grades.append(g)
	var out: Array[PackedFloat32Array] = []
	for g in grades:
		var s := PackedFloat32Array()
		for v in g:
			s.append(lerpf(lo, hi, (v - g_lo) / (g_hi - g_lo) if g_hi > g_lo else 0.0))
		out.append(s)
	return out


## Ribbon meshes of river `index`, one per run of points in the same region
## (each run repeats the next region's first point so the pieces meet).
## UV = (metres across, metres along), UV2.x = flow speed, COLOR.a = how much
## of the river shows (it fades out inside the lakes at its ends).
func _river_pieces(index: int, speed: PackedFloat32Array, bank_m: float) -> Array[ArrayMesh]:
	var r: Dictionary = _rivers[index]
	var c: PackedVector2Array = r.centre
	var level: PackedFloat32Array = r.level
	var width: PackedFloat32Array = r.width
	var along := PackedFloat32Array([0.0])
	for i in range(1, c.size()):
		along.append(along[i - 1] + c[i - 1].distance_to(c[i]))
	var out: Array[ArrayMesh] = []
	var lakes_here := _lakes_along(c, width, bank_m)
	var ends: Array[Vector2] = [c[0], c[-1]]
	var start := 0
	while start < c.size() - 1:
		var region := _region(c[start])
		var end := start + 1
		while end < c.size() - 1 and _region(c[end]) == region:
			end += 1
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var verts: Array[Vector3] = []
		var uvs: Array[Vector2] = []
		var halves: Array[float] = []
		for i in range(start, end + 1):
			var t := (c[mini(i + 1, c.size() - 1)] - c[maxi(i - 1, 0)]).normalized()
			var half := width[i] * 0.5
			var last := i == c.size() - 1
			if last or not is_fall(level[i] - level[i + 1], along[i + 1] - along[i]):
				half += bank_m  # at a crest the ground beside the water falls away
			var n := Vector2(-t.y, t.x) * half
			halves.append(half)
			for side: float in [-1.0, 1.0]:
				var m := c[i] + n * side
				var p := _world.map_to_world(Vector3(m.x, 0.0, m.y))
				verts.append(Vector3(p.x, level[i], p.z))
				uvs.append(Vector2(side * half, along[i]))
		for q in end - start:
			if is_fall(
				level[start + q] - level[start + q + 1], along[start + q + 1] - along[start + q]
			):
				continue  # Falls draws the water there
			var v := q * 2
			var corners: Array[Dictionary] = []
			for k in 4:
				var flow := Vector2(speed[start + q + (k >> 1)], halves[q + (k >> 1)])
				corners.append({"at": verts[v + k], "uv": uvs[v + k], "flow": flow})
			_ribbon_quad(st, corners, lakes_here, ends)
		var mesh := st.commit()
		if mesh.get_surface_count() > 0:  # not all of it inside a lake
			out.append(mesh)
		start = end
	return out


## The lakes a river with points `c` and these widths touches: {level,
## outline, deep: the part farther than MOUTH_M behind the shore}.
func _lakes_along(c: PackedVector2Array, width: PackedFloat32Array, bank_m: float) -> Array:
	var box := Rect2(c[0], Vector2.ZERO)
	var wide := 0.0
	for i in c.size():
		box = box.expand(c[i])
		wide = maxf(wide, width[i])
	box = box.grow(wide * 0.5 + bank_m)
	var out := []
	for lake in _lakes:
		var around := Rect2(lake.polygon[0], Vector2.ZERO)
		for p: Vector2 in lake.polygon:
			around = around.expand(p)
		if box.intersects(around):
			var deep := Geometry2D.offset_polygon(lake.polygon, -MOUTH_M)
			out.append(
				{"level": float(lake.level), "outline": lake.polygon, "deep": deep, "box": around}
			)
	return out


## One stretch of a ribbon between its `corners` {at, uv, flow}: left and right
## here, then there. By a lake it is cut into a grid; what the lake covers
## anyway is left out.
func _ribbon_quad(
	st: SurfaceTool, corners: Array[Dictionary], lakes_here: Array, ends: Array[Vector2]
) -> void:
	var box := Rect2(_on_map(corners[0].at), Vector2.ZERO)
	for k in range(1, 4):
		box = box.expand(_on_map(corners[k].at))
	var near := lakes_here.filter(
		func(l: Dictionary) -> bool:
			return box.intersects(l.box) and absf(float(l.level) - corners[0].at.y) < MOUTH_LEVEL_M
	)
	var across := 1
	var down := 1
	if not near.is_empty():
		across = ceili((corners[0].at as Vector3).distance_to(corners[1].at) / MOUTH_CELL_M)
		down = ceili((corners[0].at as Vector3).distance_to(corners[2].at) / MOUTH_CELL_M)
	var points: Array[Dictionary] = []
	for y in down + 1:
		for x in across + 1:
			var p := _between(corners, float(x) / across, float(y) / down)
			p.shown = 1.0
			for l: Dictionary in near:
				p.shown = minf(p.shown, _share_by(_on_map(p.at), l, ends))
			points.append(p)
	for y in down:
		for x in across:
			var a := y * (across + 1) + x
			var quad := [a, a + across + 1, a + 1, a + 1, a + across + 1, a + across + 2]
			if quad.all(func(k: int) -> bool: return points[k].shown <= 0.0):
				continue
			for k: int in quad:
				st.set_normal(Vector3.UP)
				st.set_uv(points[k].uv)
				st.set_uv2(points[k].flow)
				st.set_color(Color(1.0, 1.0, 1.0, points[k].shown))
				st.add_vertex(points[k].at)


func _on_map(p: Vector3) -> Vector2:
	var m := _world.world_to_map(p)
	return Vector2(m.x, m.z)


## The point `x` of the way across and `y` of the way down a stretch.
static func _between(corners: Array[Dictionary], x: float, y: float) -> Dictionary:
	var out := {}
	for key: String in ["at", "uv", "flow"]:
		var here: Variant = lerp(corners[0][key], corners[1][key], x)
		out[key] = lerp(here, lerp(corners[2][key], corners[3][key], x), y)
	return out


## How much of a river shows at `m` beside the lake `l`; `ends`: of the river.
func _share_by(m: Vector2, l: Dictionary, ends: Array[Vector2]) -> float:
	for part: PackedVector2Array in l.deep:
		if Geometry2D.is_point_in_polygon(m, part):
			return 0.0
	var share := 1.0
	for end in ends:
		if Geometry2D.is_point_in_polygon(end, l.outline):
			share = minf(share, mouth_share(m, end, l.outline))
			if m.distance_to(end) < 0.05:
				return 0.0
	if share >= 1.0 and Geometry2D.is_point_in_polygon(m, l.outline):
		share = 1.0 - smoothstep(0.0, MOUTH_M, _shore_distance(m, l.outline))
	return share


## 0..1: how much of a river that ends at `end` inside the lake `outline`
## shows at `at`: all of it up to the shore, none from MOUTH_M behind it on or,
## where it ends sooner, at its end.
static func mouth_share(at: Vector2, end: Vector2, outline: PackedVector2Array) -> float:
	if outline.is_empty() or not Geometry2D.is_point_in_polygon(at, outline):
		return 1.0
	var reach := clampf(_shore_distance(end, outline), 0.1, MOUTH_M)
	return 1.0 - smoothstep(0.0, reach, _shore_distance(at, outline))


static func _shore_distance(at: Vector2, outline: PackedVector2Array) -> float:
	var best := INF
	for i in outline.size():
		var on := Geometry2D.get_closest_point_to_segment(
			at, outline[i], outline[(i + 1) % outline.size()]
		)
		best = minf(best, at.distance_squared_to(on))
	return sqrt(best)


## True where a stream drops steeper than it can run.
static func is_fall(drop_m: float, run_m: float) -> bool:
	return drop_m > FALL_DROP_M and drop_m > run_m * 0.7


static func _region(m: Vector2) -> Vector2i:
	return Vector2i(floori(m.x / REGION_M), floori(m.y / REGION_M))
