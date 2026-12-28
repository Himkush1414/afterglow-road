class_name Landmarks
extends Node3D
## Single large models at set places, such as one very big tree: each with
## its own three detail tiers by distance and a solid shape from its middle
## tier, so limbs can be stood on. An entry with "looks" is a plain object,
## such as a carved stone: all meshes of its model as they are, each surface
## with the look named like its material. "plants" lets plants of the ground
## cover grow on and around an entry, "roof_m" is how far from its middle its
## crown keeps the rain off. Data: landmarks.json of the content.

const FILE := "landmarks.json"
const FOLIAGE := "res://shaders/foliage.gdshader"
const TIERS := 3
const TREE_KEYS := ["bark", "leaf", "height_m", "flex", "tiers_m"]
## Share of a tier's distance by which it holds on, against flicker.
const HOLD := 0.04

var errors: PackedStringArray = []
## Ground-cover groups by name that stand in for the tuning's.
var covers := {}
## The crowns that keep the rain off, as Rain.roofs wants them.
var roofs: Array[Vector4] = []


## Adds the landmarks of the content to `parent`, none without their file.
## Returns their `roofs`.
static func add_to(parent: Node, world: WorldData) -> Array[Vector4]:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return []
	var out := Landmarks.new()
	out.name = "Landmarks"
	parent.add_child(out)
	if not out.setup(world, doc.landmarks, ContentDB.root):
		Log.error("landmarks", "; ".join(out.errors))
	return out.roofs


## Places every entry of `items` on the ground of `world`; models and
## textures come from the content folder `root`.
func setup(world: WorldData, items: Array, root: String) -> bool:
	errors.clear()
	roofs.clear()
	for child in get_children():
		child.free()
	for item: Dictionary in items:
		var node := _object(item, root) if item.has("looks") else _build(item, root)
		if node == null:
			continue
		var at := world.map_to_world(Vector3(float(item.map[0]), 0.0, float(item.map[1])))
		# outside the map there is no ground to stand on: the item says how high
		var ground := float(item.y_m) if item.has("y_m") else world.height_at(at.x, at.z)
		at.y = ground - float(item.get("sink_m", 0.0))
		if item.has("y_m"):
			node.add_to_group(OuterRing.FAR_GROUP)
		node.position = at
		if item.has("roof_m"):
			roofs.append(Vector4(at.x, at.z, float(item.roof_m), at.y + float(item.height_m)))
		node.rotation.y = deg_to_rad(float(item.get("yaw_deg", 0.0)))
		add_child(node)
		for bed: Dictionary in item.get("plants", []):
			_plant(node, bed, world, root)
	return errors.is_empty()


## Distances [from, to] in metres at which tier `k` shows; to = 0: no end.
static func tier_range(tiers_m: Array, k: int) -> Vector2:
	var from := 0.0 if k == 0 else float(tiers_m[k - 1])
	return Vector2(from, float(tiers_m[k]) if k < tiers_m.size() else 0.0)


func _scene(item: Dictionary, root: String) -> Node:
	var path := root.path_join(String(item.model))
	if not ResourceLoader.exists(path):
		errors.append("%s: missing" % path)
		return null
	return (load(path) as PackedScene).instantiate()


func _object(item: Dictionary, root: String) -> Node3D:
	var scene := _scene(item, root)
	if scene == null:
		return null
	var node := Node3D.new()
	node.name = String(item.id)
	var looks := {}
	for look: String in item.looks:
		looks[look] = _look(item.looks[look], root)
	for found: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var show := MeshInstance3D.new()
		show.mesh = found.mesh
		show.transform = found.transform
		show.visibility_range_end = float(item.get("gone_m", 0.0))
		for k in found.mesh.get_surface_count():
			var own := found.mesh.surface_get_material(k)
			var look := own.resource_name if own != null else ""
			if looks.has(look):
				show.set_surface_override_material(k, looks[look])
			else:
				errors.append("%s: no look for the material '%s'" % [item.id, look])
		node.add_child(show)
		if item.get("solid", true):
			var body := StaticBody3D.new()
			var shape := CollisionShape3D.new()
			shape.shape = found.mesh.create_trimesh_shape()
			body.add_child(shape)
			body.transform = found.transform
			node.add_child(body)
	scene.free()
	return node


## The plants of `bed` on `node`: "type" of the ground cover "of" (a tuning
## group) at every [x, z] on the ground or [x, z, y] on the model, metres
## from the entry's middle, not farther than "gone_m" from the eye.
func _plant(node: Node3D, bed: Dictionary, world: WorldData, root: String) -> void:
	var cfg: Dictionary = covers.get(bed.of, {})
	if cfg.is_empty():
		cfg = ContentDB.tuning(String(bed.of))
	var type := String(bed.type)
	if not cfg.get("types", {}).has(type):
		errors.append("%s: no plant '%s' in '%s'" % [node.name, type, bed.of])
		return
	var draws := []
	for v in int(cfg.types[type].get("variants", 1)):
		draws.append([type, v])
	var make := PlantMeshes.new()
	make.cfg = cfg
	make.seed_value = int(cfg.get("seed", 0))
	make.radius_m = float(bed.get("gone_m", 40.0))
	var meshes := make.load_all(draws, root, "hi", "hi")
	errors.append_array(make.errors)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(node.name) + type)
	var low: float = cfg.types[type].get("scale", [1.0, 1.0])[0]
	var high: float = cfg.types[type].get("scale", [1.0, 1.0])[1]
	var parts: Array[Array] = []
	parts.resize(meshes.size())
	for at: Array in bed.at:
		var spot := plant_spot(node, at, world)
		var turned := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3.ONE * rng.randf_range(low, high) * float(bed.get("scale", 1.0))
		)
		parts[rng.randi() % parts.size()].append(Transform3D(turned, spot))
	for v in parts.size():
		if meshes[v] == null or parts[v].is_empty():
			continue
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_custom_data = true
		many.mesh = meshes[v]
		many.instance_count = parts[v].size()
		for i in parts[v].size():
			many.set_instance_transform(i, parts[v][i])
			many.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0.0, 0.0))
		var show := MultiMeshInstance3D.new()
		show.multimesh = many
		show.visibility_range_end = make.radius_m
		show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(show)


## Where the plant of the entry `at` stands, seen from `node`.
static func plant_spot(node: Node3D, at: Array, world: WorldData) -> Vector3:
	var spot := Vector3(float(at[0]), 0.0, float(at[1]))
	if at.size() > 2:
		spot.y = float(at[2])
		return spot
	var on := node.transform * spot
	spot.y = world.height_at(on.x, on.z) - node.position.y
	return spot


func _look(look: Dictionary, root: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.html(String(look.get("colour", "#ffffff")))
	m.roughness = float(look.get("roughness", 0.9))
	m.metallic = float(look.get("metallic", 0.0))
	m.albedo_texture = _texture(look, "albedo", root)
	m.normal_texture = _texture(look, "normal", root)
	m.normal_enabled = m.normal_texture != null
	# one picture: red how much light reaches it, green roughness, blue metal
	var worn := _texture(look, "worn", root)
	if worn != null:
		m.ao_enabled = true
		m.ao_texture = worn
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = worn
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic_texture = worn
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return m


func _texture(look: Dictionary, key: String, root: String) -> Texture2D:
	if not look.has(key):
		return null
	var path := root.path_join(String(look[key]))
	if ResourceLoader.exists(path):
		return load(path)
	errors.append("%s: missing" % path)
	return null


func _build(item: Dictionary, root: String) -> Node3D:
	for key: String in TREE_KEYS:
		if not item.has(key):
			errors.append("%s: neither looks nor %s" % [item.id, key])
			return null
	var path := root.path_join(String(item.model))
	var scene := _scene(item, root)
	if scene == null:
		return null
	var meshes: Array[Mesh] = []
	for k in TIERS:
		var found := scene.find_children("*_t%d" % k, "MeshInstance3D", true, false)
		if not found.is_empty():
			meshes.append((found[0] as MeshInstance3D).mesh)
	scene.free()
	if meshes.size() < TIERS:
		errors.append("%s: needs %d tiers" % [path, TIERS])
		return null
	var node := Node3D.new()
	node.name = String(item.id)
	var tiers_m: Array = item.tiers_m
	for k in TIERS:
		var show := _part(TreeModels.merged_surfaces(meshes[k]), _material(item, k, root))
		var reach := tier_range(tiers_m, k)
		show.visibility_range_begin = reach.x
		show.visibility_range_begin_margin = reach.x * HOLD
		show.visibility_range_end = reach.y
		show.visibility_range_end_margin = reach.y * HOLD
		show.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if k == 1
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		node.add_child(show)
		if k == 1:  # near by it casts the shadow of the finest tier
			var shade := _part(show.mesh, show.material_override)
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shade.visibility_range_end = reach.x
			node.add_child(shade)
	if item.get("solid", true):
		node.add_child(_solid(meshes[1]))
	return node


func _part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.material_override = material
	return out


## The first surface (bark) as a solid that can be walked and climbed on.
func _solid(mesh: Mesh) -> StaticBody3D:
	var bark := ArrayMesh.new()
	bark.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
	var shape := CollisionShape3D.new()
	shape.shape = bark.create_trimesh_shape()
	var body := StaticBody3D.new()
	body.add_child(shape)
	return body


func _material(item: Dictionary, tier: int, root: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(FOLIAGE)
	m.set_shader_parameter("tier", tier)
	m.set_shader_parameter("tier_fade", false)
	m.set_shader_parameter("height_m", float(item.height_m))
	m.set_shader_parameter("flex", float(item.flex))
	var sets := {"bark_albedo": "bark/_ah", "bark_nra": "bark/_nra"}
	sets.merge({"leaf_albedo": "leaf/_ca", "leaf_nra": "leaf/_nra"})
	for key: String in sets:
		var part: PackedStringArray = sets[key].split("/")
		var path := root.path_join(String(item[part[0]]) + part[1] + ".png")
		if ResourceLoader.exists(path):
			m.set_shader_parameter(key, load(path))
		else:
			errors.append("%s: missing" % path)
	return m
