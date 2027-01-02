class_name OuterRing
extends Node3D
## The outer ring (05 §4 stage 12a): meshes from world/outer.bin around the
## map that closes the view from high ground. No collision, no trees. The
## cells inside the map are left out; a skirt hangs from the inner edge.
## Colours come from the terrain's layers (their mean albedo): by height band
## (tuning terrain.outer_layers), then by slope (terrain.slope_layers).

const FILE := "outer.bin"
const SHADER := "res://shaders/outer_ring.gdshader"
## Grid of 04 §2: 160 cells of 128 m; the first grid line at map -6144.
## Another world says its own (meta "outer_cells" and "outer_corner_m").
const CELLS := 160
const CELL_M := 128.0
const LO_M := -6144.0
## The ring is cut like a cake, so that what is behind the viewer is not drawn.
const SECTORS := 12
## Nodes of this group are meant to stand outside the map, on the outer ring.
const FAR_GROUP := &"far_scenery"
## Fields of flowers the shader has room for.
const MAX_FIELDS := 6
## Stretches of land with woods of their own colours the shader has room for.
const MAX_WOODS := 4
## Colour of a layer without a texture (sample content).
const FALLBACK := Color(0.45, 0.45, 0.42)

var errors: PackedStringArray = []
var triangles := 0


## Builds the ring for `world`; `means` holds the linear mean colour of each
## of `layers` (missing ones use FALLBACK). Returns false when the file is
## listed but broken; a world without the file has no ring (true, hidden).
func setup(world: WorldData, layers: Array, means: Array[Color]) -> bool:
	errors.clear()
	visible = false
	if not world.hashes.has(FILE):
		return true
	var n := world.outer_cells + 1
	var raw := world.read_layer(FILE, n * n * 2)
	if raw.is_empty():
		errors.append_array(world.errors)
		return false
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for i in n * n:
		heights[i] = world.outer_height_of_code(raw.decode_u16(i * 2))
	var cfg := ContentDB.tuning("terrain")
	var bands: Array = []
	for b: Dictionary in cfg.get("outer_layers", []):
		bands.append([float(b.below_m), _colour(means, layers, b.layer)])
	var slopes: Array = []
	for s: Dictionary in cfg.get("slope_layers", []):
		slopes.append([float(s.deg), _colour(means, layers, s.layer)])
	var shape := {
		"n": n,
		"cell_m": CELL_M,
		"lo_m": world.outer_corner_m,
		"map_lo_m": world.corner_m,
		"map_m": world.size_m,
		"origin": world.origin_offset_m,
		"skirt_m": float(cfg.get("outer_skirt_m", 0.0)),
	}
	var whole := build_mesh(heights, shape, bands, slopes)
	triangles = whole.surface_get_array_index_len(0) / 3
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	_paint(mat, world, cfg)
	for old in get_children():
		old.free()
	for part in sectors(whole, SECTORS):
		var piece := MeshInstance3D.new()
		piece.mesh = part
		piece.material_override = mat
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(piece)
	for lake: Dictionary in cfg.get("outer_lakes", []):
		add_child(_lake(lake, world))
	visible = true
	return true


## Fields of flowers that go on outside the map (tuning terrain.outer_fields)
## and the height from which snow lies on the mountains (0: none).
func _paint(mat: ShaderMaterial, world: WorldData, cfg: Dictionary) -> void:
	var rows := PackedVector4Array()
	rows.resize(MAX_FIELDS)
	var fields: Array = cfg.get("outer_fields", [])
	for i in mini(fields.size(), MAX_FIELDS):
		var f: Dictionary = fields[i]
		var at := Vector2(float(f.x), float(f.z)) - Vector2.ONE * world.corner_m
		rows[i] = Vector4(at.x, at.y, float(f.full_m), float(f.none_m))
	mat.set_shader_parameter("fields", rows)
	mat.set_shader_parameter("field_count", mini(fields.size(), MAX_FIELDS))
	mat.set_shader_parameter("origin_offset", world.grid_offset_m)
	mat.set_shader_parameter("ground_noise", ImageTexture.create_from_image(Terrain.noise_image()))
	mat.set_shader_parameter("snow_from_m", float(cfg.get("outer_snow_m", 0.0)))
	var low: Dictionary = cfg.get("outer_snow_low", {})
	if not low.is_empty():
		var at := Vector2(float(low.x), float(low.z)) - Vector2.ONE * world.corner_m
		mat.set_shader_parameter(
			"snow_low", Vector4(at.x, at.y, float(low.full_m), float(low.none_m))
		)
		mat.set_shader_parameter("snow_lower_m", float(low.lower_m))
	_plant(mat, world, cfg.get("outer_woods", {}))
	if fields.is_empty():
		return
	var sets := FlowerDrifts.shader_sets(
		[ContentDB.tuning("bloom"), ContentDB.tuning("field_bloom")], world.corner_m
	)
	for key: String in sets:
		mat.set_shader_parameter(key, sets[key])


## Woods beyond the map (tuning terrain.outer_woods: "share" of the land, and
## "stands" {x, z, full_m, none_m, dark, light}; the first one is everywhere).
static func _plant(mat: ShaderMaterial, world: WorldData, cfg: Dictionary) -> void:
	var stands: Array = cfg.get("stands", [])
	var n := mini(stands.size(), MAX_WOODS)
	mat.set_shader_parameter("woods_count", n)
	if n == 0:
		return
	var at := PackedVector4Array()
	var dark := PackedColorArray()
	var light := PackedColorArray()
	for i in MAX_WOODS:
		var s: Dictionary = stands[mini(i, n - 1)]
		at.append(
			Vector4(
				float(s.x) - world.corner_m,
				float(s.z) - world.corner_m,
				float(s.full_m),
				float(s.none_m)
			)
		)
		dark.append(Color(String(s.dark)))
		light.append(Color(String(s.light)))
	mat.set_shader_parameter("woods_share", float(cfg.share))
	mat.set_shader_parameter("woods_at", at)
	mat.set_shader_parameter("woods_dark", dark)
	mat.set_shader_parameter("woods_light", light)


## A sheet of still water outside the map (tuning terrain.outer_lakes): too far
## away for waves, it only mirrors the sky. The land rises through its edge.
static func _lake(cfg: Dictionary, world: WorldData) -> MeshInstance3D:
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(float(cfg.a_m), float(cfg.b_m)) * 2.0
	var look := StandardMaterial3D.new()
	look.albedo_color = Color(0.05, 0.10, 0.14)
	look.roughness = 0.08
	look.metallic = 0.4
	sheet.material = look
	var out := MeshInstance3D.new()
	out.name = "FarLake"
	out.add_to_group(FAR_GROUP)
	out.mesh = sheet
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.position = world.map_to_world(Vector3(float(cfg.x), float(cfg.level_m), float(cfg.z)))
	return out


## Linear mean colour of an image with mipmaps: its 1 x 1 mip.
static func mean_colour(img: Image) -> Color:
	var im := img
	if im.is_compressed():
		im = img.duplicate()
		im.decompress()
	if im.get_format() != Image.FORMAT_RGBA8:
		im = im.duplicate()
		im.convert(Image.FORMAT_RGBA8)
	if not im.has_mipmaps():
		im = im.duplicate()
		im.generate_mipmaps()
	var off := im.get_mipmap_offset(im.get_mipmap_count())
	var d := im.get_data()
	return Color8(d[off], d[off + 1], d[off + 2]).srgb_to_linear()


static func _colour(means: Array[Color], layers: Array, layer: String) -> Color:
	var i := layers.find(layer)
	return means[i] if i >= 0 and i < means.size() else FALLBACK.srgb_to_linear()


## Colour of a vertex: the first height band whose top is above it, then the
## steepest slope layer it exceeds.
static func colour_at(y: float, slope_deg: float, bands: Array, slopes: Array) -> Color:
	var c := FALLBACK.srgb_to_linear()
	for b: Array in bands:
		if y < b[0]:
			c = b[1]
			break
	for s: Array in slopes:
		if slope_deg > s[0]:
			c = s[1]
	return c


## `whole` cut into `n` sectors around the middle; each triangle is in one.
static func sectors(whole: ArrayMesh, n: int) -> Array[ArrayMesh]:
	var from := whole.surface_get_arrays(0)
	var verts: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = from[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = from[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = from[Mesh.ARRAY_INDEX]
	var middle := whole.get_aabb().get_center()
	var lists: Array[PackedInt32Array] = []
	lists.resize(n)
	for t in range(0, idx.size(), 3):
		var c := (verts[idx[t]] + verts[idx[t + 1]] + verts[idx[t + 2]]) / 3.0 - middle
		var k := clampi(floori((atan2(c.z, c.x) / TAU + 0.5) * n), 0, n - 1)
		lists[k].append_array([idx[t], idx[t + 1], idx[t + 2]])
	var out: Array[ArrayMesh] = []
	for list in lists:
		if list.is_empty():
			continue
		var place := {}
		var v := PackedVector3Array()
		var nn := PackedVector3Array()
		var c := PackedColorArray()
		var order := PackedInt32Array()
		for i in list:
			if not place.has(i):
				place[i] = v.size()
				v.append(verts[i])
				nn.append(normals[i])
				c.append(colours[i])
			order.append(place[i])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = nn
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_INDEX] = order
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.append(m)
	return out


## The ring mesh: every grid cell outside the map, plus a double-sided skirt
## of skirt_m down from the inner edge. Vertices in engine coordinates.
static func build_mesh(
	h: PackedFloat32Array, shape: Dictionary, bands: Array, slopes: Array
) -> ArrayMesh:
	var n: int = shape.n
	var cell: float = shape.cell_m
	var lo: float = shape.lo_m
	var origin: float = shape.origin
	var inner := float(shape.get("map_lo_m", 0.0)) - lo
	var inner0 := int(round(inner / cell))
	var inner1 := int(round((inner + float(shape.map_m)) / cell))
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	for j in n:
		for i in n:
			var y := h[j * n + i]
			var dx := h[j * n + mini(i + 1, n - 1)] - h[j * n + maxi(i - 1, 0)]
			var dz := h[mini(j + 1, n - 1) * n + i] - h[maxi(j - 1, 0) * n + i]
			var sx := float(mini(i + 1, n - 1) - maxi(i - 1, 0)) * cell
			var sz := float(mini(j + 1, n - 1) - maxi(j - 1, 0)) * cell
			var nrm := Vector3(-dx / sx, 1.0, -dz / sz).normalized()
			verts.append(Vector3(lo + i * cell - origin, y, lo + j * cell - origin))
			normals.append(nrm)
			colours.append(colour_at(y, rad_to_deg(acos(nrm.y)), bands, slopes))
	var idx := PackedInt32Array()
	for j in n - 1:
		for i in n - 1:
			if i >= inner0 and i < inner1 and j >= inner0 and j < inner1:
				continue
			var a := j * n + i
			idx.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	var skirt: float = shape.skirt_m
	if skirt > 0.0:
		var loop: Array[Vector2i] = []
		for k in range(inner0, inner1):
			loop.append(Vector2i(k, inner0))
		for k in range(inner0, inner1):
			loop.append(Vector2i(inner1, k))
		for k in range(inner1, inner0, -1):
			loop.append(Vector2i(k, inner1))
		for k in range(inner1, inner0, -1):
			loop.append(Vector2i(inner0, k))
		for e in loop.size():
			var p: Vector2i = loop[e]
			var q: Vector2i = loop[(e + 1) % loop.size()]
			var top_a := p.y * n + p.x
			var top_b := q.y * n + q.x
			var base := verts.size()
			for t: int in [top_a, top_b]:
				verts.append(verts[t] - Vector3(0.0, skirt, 0.0))
				normals.append(normals[t])
				colours.append(colours[t])
			idx.append_array([top_a, top_b, base, top_b, base + 1, base])
			idx.append_array([top_a, base, top_b, top_b, base, base + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
