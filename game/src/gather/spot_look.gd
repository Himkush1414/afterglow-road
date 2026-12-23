class_name SpotLook
extends RefCounted
## What a place to gather at looks like, from the "look" of its kind: plants
## of real blades (GrassBlades), mushrooms, one of several models, or, without
## a look, the loose item itself. "left" is what stays when it is gathered.
## Meshes are made once per look and variant and shared.

const VARIANTS := 3
const BLADE_SHADER := "res://shaders/grass.gdshader"
const CAP_SIDES := 9
## How much brighter a plant is while it is looked at.
const FOCUS_GAIN := 1.7

static var _meshes := {}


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
	var scales: Array = look.get("scale", [1, 1])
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


static func _shared(key: Array, make: Callable) -> Mesh:
	var h := hash(key)
	if not _meshes.has(h):
		_meshes[h] = make.call()
	return _meshes[h]


static func _plant(blades: Dictionary, variant: int) -> Mesh:
	var mesh := GrassBlades.mesh(blades, 7919 + variant, 3)
	mesh.surface_set_material(0, _plant_material(blades, 1.0))
	mesh.set_meta(Interactable.OWN_LOOK, _plant_material(blades, FOCUS_GAIN))
	return mesh


static func _plant_material(blades: Dictionary, gain: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(BLADE_SHADER)
	mat.set_shader_parameter("blades", true)
	var names := {"colour": "colour", "colour_dry": "dry_colour"}
	names.merge({"head_colour": "head_colour", "centre_colour": "centre_colour"})
	for param: String in names:
		if blades.has(names[param]):
			var c := Color.html(blades[names[param]])
			mat.set_shader_parameter(param, Color(c.r * gain, c.g * gain, c.b * gain))
	mat.set_shader_parameter("blade_height_m", float(blades.height_m[1]))
	mat.set_shader_parameter("radius_m", 1000.0)  # the node's own range ends it
	return mat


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
