class_name SpotLook
extends RefCounted
## What a place to gather at looks like, from the "look" of its kind: plants
## of real blades (GrassBlades), mushrooms, a rock (one of the RockKit models),
## a heap of earth, or, without a look, the loose item itself. "left" is what
## stays when it is gathered. Meshes are made once per look and variant and
## shared.

const VARIANTS := 3
const BLADE_SHADER := "res://shaders/grass.gdshader"
const STONE_SHADER := "res://shaders/node_rock.gdshader"
const CAP_SIDES := 9
const HEAP_SIDES := 32
const HEAP_RINGS := 14
## How far the edge of a heap goes under the ground it lies on.
const HEAP_EDGE_M := 0.28
## How much brighter a plant is while it is looked at.
const FOCUS_GAIN := 1.7
## The same for plants: thin leaves already let the light through.
const PLANT_GAIN := 1.35

static var _meshes := {}
static var _stones := {}
static var _noise: ImageTexture


## The look of kind `k` in the size `size` (0..1), or null when nothing is to
## be seen. `pick` chooses among variants; `left`: gathered.
static func build(k: Dictionary, pick: int, size: float, left: bool) -> Node3D:
	var look: Dictionary = k.look
	if left:
		look = look.get("left", {})
		if look.is_empty():
			return null
	elif look.is_empty():
		var item := WorldItem.visual_of(k.item, pick)
		var big: Array = k.get("size", [1, 1])
		item.scale *= lerpf(float(big[0]), float(big[1]), size)
		item.position.y = -bounds(item).position.y - 0.005
		return item
	var node := MeshInstance3D.new()
	if look.has("blades"):
		node.mesh = _shared(
			[look.blades, pick % VARIANTS], _plant.bind(look.blades, pick % VARIANTS)
		)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not left:
			node.set_meta(Interactable.OWN_LOOK, node.mesh.get_meta(Interactable.OWN_LOOK))
	elif look.has("mushrooms"):
		var m: Dictionary = look.mushrooms
		node.mesh = _shared([m, pick % VARIANTS], mushrooms.bind(m, pick % VARIANTS))
	elif look.has("rock"):
		var models: Array = look.rock.models
		node.mesh = RockKit.shared().mesh(str(models[pick % models.size()]))
		_stony(node, look.rock, left)
	elif look.has("heap"):
		node.mesh = _shared([look.heap, pick % VARIANTS], heap.bind(look.heap, pick % VARIANTS))
		_stony(node, look.heap, left)
	var scales: Array = look.get("scale", [1, 1])
	node.position.y = -float(look.get("sink_m", 0.0))
	node.scale = Vector3.ONE * lerpf(float(scales[0]), float(scales[1]), size)
	return node


## Hides `look` beyond `range_m` softly.
static func fade_at(look: Node3D, range_m: float) -> void:
	for n: Node in [look] + look.find_children("*", "GeometryInstance3D", true, false):
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).visibility_range_end = range_m


## The box around all meshes at or below `root`, in its parent's frame.
static func bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for n: Node in [root] + root.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		var t := Transform3D.IDENTITY
		var at: Node = m
		while at != root.get_parent() and at is Node3D:
			t = (at as Node3D).transform * t
			at = at.get_parent()
		var box := t * m.mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


## A convex shape around the mesh of `look`, in its parent's frame.
static func hull(look: Node3D) -> Shape3D:
	var node := look as MeshInstance3D
	if node == null or node.mesh == null:
		return null
	var key := hash([node.mesh, "hull"])
	if not _meshes.has(key):
		_meshes[key] = node.mesh.create_convex_shape(true, true)
	var points: PackedVector3Array = (_meshes[key] as ConvexPolygonShape3D).points
	for i in points.size():
		points[i] = node.transform * points[i]
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


static func _shared(key: Array, make: Callable) -> Mesh:
	var h := hash(key)
	if not _meshes.has(h):
		_meshes[h] = make.call()
	return _meshes[h]


static func _plant(blades: Dictionary, variant: int) -> Mesh:
	var mesh := GrassBlades.mesh(blades, 7919 + variant, 3)
	mesh.surface_set_material(0, _plant_material(blades, 1.0))
	mesh.set_meta(Interactable.OWN_LOOK, _plant_material(blades, PLANT_GAIN))
	return mesh


## `c` times `gain`, but no brighter than white: a pale flower keeps its
## colour and does not glow.
static func brighter(c: Color, gain: float) -> Color:
	var most := maxf(maxf(c.r, c.g), c.b)
	var k := minf(gain, maxf(1.0 / maxf(most, 0.001), 1.0))
	return Color(c.r * k, c.g * k, c.b * k)


static func _plant_material(blades: Dictionary, gain: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(BLADE_SHADER)
	mat.set_shader_parameter("blades", true)
	var names := {"colour": "colour", "colour_dry": "dry_colour"}
	names.merge({"head_colour": "head_colour", "centre_colour": "centre_colour"})
	for param: String in names:
		if blades.has(names[param]):
			var c := Color.html(blades[names[param]])
			mat.set_shader_parameter(param, brighter(c, gain))
	mat.set_shader_parameter("blade_height_m", float(blades.height_m[1]))
	mat.set_shader_parameter("radius_m", 1000.0)  # the node's own range ends it
	return mat


## Gives `node` the stone material of `cfg` (layer, tint, vein, vein_share,
## vein_metal), and the brighter one for being looked at.
static func _stony(node: MeshInstance3D, cfg: Dictionary, left: bool) -> void:
	node.material_override = _stone_material(cfg, 1.0)
	if not left:
		node.set_meta(Interactable.OWN_LOOK, _stone_material(cfg, FOCUS_GAIN))


static func _stone_material(cfg: Dictionary, gain: float) -> ShaderMaterial:
	var key := hash([cfg, gain])
	if _stones.has(key):
		return _stones[key]
	var mat := ShaderMaterial.new()
	mat.shader = load(STONE_SHADER)
	var maps := RockKit.layer_maps(str(cfg.get("layer", "")))
	mat.set_shader_parameter("textured", not maps.is_empty())
	if not maps.is_empty():
		mat.set_shader_parameter("albedo_height", maps[0])
		mat.set_shader_parameter("normal_rough_ao", maps[1])
	if _noise == null:
		_noise = ImageTexture.create_from_image(Terrain.noise_image())
	mat.set_shader_parameter("ground_noise", _noise)
	var tint: Array = cfg.get("tint", [1, 1, 1])
	mat.set_shader_parameter("tint", Vector3(tint[0], tint[1], tint[2]))
	if cfg.has("vein"):
		mat.set_shader_parameter("vein_color", Color.html(cfg.vein))
		mat.set_shader_parameter("vein_share", float(cfg.get("vein_share", 0.3)))
		mat.set_shader_parameter("vein_metal", float(cfg.get("vein_metal", 0.0)))
	mat.set_shader_parameter("gain", gain)
	_stones[key] = mat
	return mat


## A low heap of earth, radius_m wide and height_m high, lumpy; a negative
## height is a dug hollow with a raised rim. Its edge goes under the ground.
static func heap(cfg: Dictionary, variant: int) -> Mesh:
	var noise := FastNoiseLite.new()
	noise.seed = 4243 + variant
	noise.frequency = 0.9
	noise.fractal_octaves = 3
	var radius := float(cfg.radius_m)
	var height := float(cfg.height_m)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in HEAP_RINGS + 1:
		var t := float(ring) / HEAP_RINGS
		for i in HEAP_SIDES:
			var a := TAU * i / HEAP_SIDES
			var way := Vector2(cos(a), sin(a))
			var wide := radius * (1.0 + 0.55 * noise.get_noise_2dv(way * 1.3))
			var p := way * wide * t
			# runs out flat, as earth does; a steep rim looks like a loaf
			var rise := height * pow(1.0 - t * t, 1.7)
			if height < 0.0:
				rise = -height * 0.7 * sin(t * PI) + height * 0.4 * (1.0 - t)
			var lump := noise.get_noise_3d(p.x * 1.6, 7.0, p.y * 1.6) * absf(height) * 0.7
			var y := rise + lump * (1.0 - t * t) - HEAP_EDGE_M * smoothstep(0.82, 1.0, t)
			st.add_vertex(Vector3(p.x, y, p.y))
	for ring in HEAP_RINGS:
		for i in HEAP_SIDES:
			var o := ring * HEAP_SIDES + i
			var e := ring * HEAP_SIDES + (i + 1) % HEAP_SIDES
			for v: int in [o, o + HEAP_SIDES, e, e, o + HEAP_SIDES, e + HEAP_SIDES]:
				st.add_index(v)
	st.generate_normals()
	return st.commit()


## A group of `count` mushrooms within spread_m: a bent stem and a round cap,
## height_m [low, high], cap_m [low, high] (radius), colours cap and stem.
static func mushrooms(cfg: Dictionary, variant: int) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 + variant
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cap := Color.html(cfg.cap)
	var stem := Color.html(cfg.stem)
	var first := 0
	for i in int(cfg.count):
		var a := rng.randf() * TAU
		var root := Vector3(cos(a), 0.0, sin(a)) * sqrt(rng.randf()) * float(cfg.spread_m)
		var h := rng.randf_range(float(cfg.height_m[0]), float(cfg.height_m[1]))
		var r := rng.randf_range(float(cfg.cap_m[0]), float(cfg.cap_m[1]))
		var top := root + Vector3(rng.randf_range(-0.2, 0.2), 1.0, rng.randf_range(-0.2, 0.2)) * h
		var shade := rng.randf_range(0.8, 1.1)
		# rings from the ground up: [height share, radius, colour, along the stem]
		var rings := [
			[root - Vector3(0, 0.01, 0), r * 0.32, stem],
			[root.lerp(top, 0.5), r * 0.24, stem],
			[top, r * 0.26, stem * 0.7],
			[top - Vector3(0, r * 0.12, 0), r, cap * 0.8],
			[top + Vector3(0, r * 0.22, 0), r * 0.92, cap],
			[top + Vector3(0, r * 0.48, 0), r * 0.55, cap],
			[top + Vector3(0, r * 0.58, 0), 0.0005, cap],
		]
		for ring: Array in rings:
			for s in CAP_SIDES + 1:
				var b := TAU * float(s % CAP_SIDES) / CAP_SIDES
				var c: Color = ring[2]
				st.set_color(Color(c.r * shade, c.g * shade, c.b * shade))
				st.add_vertex((ring[0] as Vector3) + Vector3(cos(b), 0.0, sin(b)) * float(ring[1]))
		var row := CAP_SIDES + 1
		for g in rings.size() - 1:
			for s in CAP_SIDES:
				var o := first + g * row + s
				for v: int in [o, o + 1, o + row, o + 1, o + row + 1, o + row]:
					st.add_index(v)
		first += rings.size() * row
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.7
	st.set_material(mat)
	return st.commit()
