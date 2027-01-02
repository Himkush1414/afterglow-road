class_name Landmarks
extends Node3D
## Single large models at set places, such as one very big tree: each with its own
## three detail tiers by distance and a solid shape from its middle tier, so limbs
## can be stood on. An entry with "looks" is a plain object, such as a carved stone:
## all meshes of its model as they are, each surface with the look named like its
## material; the look {"masonry": true, "moss": 0..1} is the stone of ruined houses,
## {"stonework": true, "moss", "tint", "gain"} that of very large buildings (tint_of;
## "roof" {"tint", "gain"}: its slates), {"weathered": true, "albedo", "normal", "map_m",
## "grain", "relief", "plain", "second", "moss", "tint", "gain"} a modelled body whose surface is
## laid on from three sides (weathered.gdshader), {"cloth": true, "albedo", "long_m", "flies",
## "behind_m", "gain"} cloth in the wind (cloth.gdshader), which stops nobody, with "motion"
## and "motion_grid", "motion_fps", "high_m" one whose motion is recorded, {"cave": true,
## "albedo", "normal", "tint", "map_m", "gain"} the rock inside a cave (Caves) and
## {"crystal": true, "gain"} what shines in it. "far_model" is
## a simpler model of the same shape that takes over "far_from_m" away; with "stream"
## the close-up one is only loaded while the eye is near (NearModels). "burns"
## [[x, y, z, size], ...] are the marks of great fires on stonework, in metres from
## its middle. "plants" lets plants of the ground cover grow on and around an entry,
## "roof_m" is how far from its middle its crown keeps the rain off. Data:
## landmarks.json of the content.

const FILE := "landmarks.json"
const FOLIAGE := "res://shaders/foliage.gdshader"
const CLOTH := "res://shaders/cloth.gdshader"
const CAVE := "res://shaders/cave.gdshader"
const CRYSTAL := "res://shaders/crystal.gdshader"
const TIERS := 3
const TREE_KEYS := ["bark", "leaf", "height_m", "flex", "tiers_m"]
## So many marks of fire one mesh can show.
const BURNS := 6
## Share of a tier's distance by which it holds on, against flicker.
const HOLD := 0.04
## Side of the patches plants with a near and a far form are seen in (m).
const PATCH_M := 8.0

var errors: PackedStringArray = []
## Ground-cover groups by name that stand in for the tuning's.
var covers := {}
## The crowns that keep the rain off, as Rain.roofs wants them.
var roofs: Array[Vector4] = []
## While the entries are placed: path -> model, look -> material, mesh -> its
## solid shape, each made once for all entries that share them.
var _models := {}
var _looks := {}
var _solids := {}
## Tree model -> its merged tier meshes and solid shape.
var _trees := {}
## What NearModels gets: [node, path, from, make].
var _near: Array[Array] = []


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
	_models.clear()
	_looks.clear()
	_solids.clear()
	_trees.clear()
	if not _near.is_empty():
		var streams := NearModels.new()
		add_child(streams)
		for one in _near:
			streams.add.callv(one)
		_near.clear()
	return errors.is_empty()


## The colour of a look's stone: its "tint", made lighter by its "gain".
static func tint_of(look: Dictionary) -> Color:
	var own := Color.html(String(look.get("tint", "#ffffff"))).srgb_to_linear()
	var gain := float(look.get("gain", 1.0))
	return Color(own.r * gain, own.g * gain, own.b * gain).linear_to_srgb()


## The colour of a look's slates: its "roof", else like its stone.
static func roof_of(look: Dictionary) -> Color:
	return tint_of(look.get("roof", look))


## Distances [from, to] in metres at which tier `k` shows; to = 0: no end.
static func tier_range(tiers_m: Array, k: int) -> Vector2:
	var from := 0.0 if k == 0 else float(tiers_m[k - 1])
	return Vector2(from, float(tiers_m[k]) if k < tiers_m.size() else 0.0)


func _scene(item: Dictionary, root: String) -> Node:
	var path := root.path_join(String(item.model))
	if not ResourceLoader.exists(path):
		errors.append("%s: missing" % path)
		return null
	if not _models.has(path):
		_models[path] = load(path)
	return (_models[path] as PackedScene).instantiate()


func _object(item: Dictionary, root: String) -> Node3D:
	var node := Node3D.new()
	node.name = String(item.id)
	var looks := {}
	for look: String in item.looks:
		if not _looks.has(item.looks[look]):
			_looks[item.looks[look]] = _look(item.looks[look], root)
		looks[look] = _looks[item.looks[look]]
	var gone := float(item.get("gone_m", 0.0))
	var solid := bool(item.get("solid", true))
	var found := true
	if item.has("far_model"):
		# far away, for the shadow and to stand on a simpler model does
		var from := float(item.far_from_m)
		var far := item.duplicate()
		far.model = item.far_model
		var near := func(scene: PackedScene) -> void:
			_models[root.path_join(String(item.model))] = scene
			var there := node.get_children()
			_show(node, item, looks, root, Vector2(0.0, from), false, false)
			var close: Array[Node] = []
			for m: Node in node.get_children():
				if not there.has(m):
					close.append(m)
			hand_over(node, close)
			_models.clear()
		if item.get("stream", false):
			found = _show(node, far, looks, root, Vector2(from, gone), true, solid)
			_near.append([node, root.path_join(String(item.model)), from, near])
		else:
			found = _show(node, item, looks, root, Vector2(0.0, from), false, false)
			var close := node.get_children()
			found = _show(node, far, looks, root, Vector2(from, gone), true, solid) and found
			hand_over(node, close)
	else:
		found = _show(node, item, looks, root, Vector2(0.0, gone), true, solid)
	if not found:
		node.free()
		return null
	return node


## The meshes `close` of `node` are seen exactly as long as the far model's first
## mesh is not. Each measures the distance from its own middle: a part high
## above the rest would be gone before the far model comes.
static func hand_over(node: Node3D, close: Array[Node]) -> void:
	var main: MeshInstance3D = null
	for m: Node in node.get_children():
		var show := m as MeshInstance3D
		if show == null or close.has(m):
			continue
		if show.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			main = show
			break
	if main == null:
		return
	var middle := main.transform * main.mesh.get_aabb().get_center()
	for m: Node in close:
		var show := m as MeshInstance3D
		if show == null:
			continue
		var off := (show.transform * show.mesh.get_aabb().get_center()).distance_to(middle)
		show.visibility_range_end += off
		show.visibility_parent = show.get_path_to(main)


## Adds the meshes of the item's model to `node`, seen between the distances
## `seen` (y = 0: no end). A model that is only seen from afar casts its
## shadow from near by too.
func _show(
	node: Node3D,
	item: Dictionary,
	looks: Dictionary,
	root: String,
	seen: Vector2,
	shadow: bool,
	solid: bool
) -> bool:
	var scene := _scene(item, root)
	if scene == null:
		return false
	for found: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var show := MeshInstance3D.new()
		show.mesh = found.mesh
		show.transform = found.transform
		show.visibility_range_begin = seen.x
		show.visibility_range_begin_margin = seen.x * HOLD
		show.visibility_range_end = seen.y
		if not shadow:
			show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			show.visibility_range_end_margin = seen.y * HOLD
		var cloth := false
		for k in found.mesh.get_surface_count():
			var own := found.mesh.surface_get_material(k)
			var look := own.resource_name if own != null else ""
			if looks.has(look):
				show.set_surface_override_material(k, looks[look])
				if item.looks[look].get("cloth", false):
					cloth = true
					# the wind carries it out of its own box
					show.extra_cull_margin = found.mesh.get_aabb().size.length()
				elif looks[look] is ShaderMaterial and not _is_glowing(item.looks[look]):
					var moss := float(item.looks[look].get("moss", 0.0))
					show.set_instance_shader_parameter("moss", moss)
					if item.looks[look].has("tint"):
						show.set_instance_shader_parameter("tint", tint_of(item.looks[look]))
						if item.looks[look].get("stonework", false):
							show.set_instance_shader_parameter(
								"roof_tint", roof_of(item.looks[look])
							)
							_burn(show, item.get("burns", []))
			else:
				errors.append("%s: no look for the material '%s'" % [item.id, look])
		node.add_child(show)
		if shadow and seen.x > 0.0:
			var shade := show.duplicate() as MeshInstance3D
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shade.visibility_range_begin = 0.0
			shade.visibility_range_begin_margin = 0.0
			shade.visibility_range_end = seen.x
			node.add_child(shade)
		if solid and not cloth:
			var body := StaticBody3D.new()
			body.collision_layer |= Region.CLIFF_LAYERS  # it keeps rain and wind off too
			var shape := CollisionShape3D.new()
			if not _solids.has(found.mesh):
				_solids[found.mesh] = SolidShape.of(found.mesh)
			shape.shape = _solids[found.mesh]
			body.add_child(shape)
			body.transform = found.transform
			node.add_child(body)
	scene.free()
	return true


## Gives `show` the marks of fire that reach its mesh.
func _burn(show: MeshInstance3D, burns: Array) -> void:
	var marks := burns_on(show.mesh.get_aabb(), burns)
	for i in marks.size():
		show.set_instance_shader_parameter("burn_%d" % i, marks[i])


## Those of `burns` that reach into `box`, at most BURNS, the largest first.
static func burns_on(box: AABB, burns: Array) -> Array[Vector4]:
	var out: Array[Vector4] = []
	for b: Array in burns:
		var at := Vector3(b[0], b[1], b[2])
		if at.distance_to(at.clamp(box.position, box.end)) < float(b[3]) * 2.0:
			out.append(Vector4(at.x, at.y, at.z, float(b[3])))
	out.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.w > b.w)
	return out.slice(0, BURNS)


## The plants of `bed` on `node`: "type" of the ground cover "of" (a tuning
## group) at every [x, z] on the ground or [x, z, y] on the model, metres
## from the entry's middle, or in "rows" (see row_spots), not farther than
## "gone_m" from the eye; farther than "near_m" in their simpler form.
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
	var near := float(bed.get("near_m", 0.0))
	var simple := make.far_of(draws, meshes) if near > 0.0 else meshes
	# seen by distance in patches: [patch, variant] -> places
	var parts := {}
	var spots: Array = bed.get("at", [])
	if bed.has("rows"):
		spots = spots + row_spots(bed.rows, rng)
	for at: Array in spots:
		var spot := plant_spot(node, at, world)
		var turned := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3.ONE * rng.randf_range(low, high) * float(bed.get("scale", 1.0))
		)
		var patch := (
			Vector2i((Vector2(spot.x, spot.z) / PATCH_M).floor()) if near > 0.0 else Vector2i.ZERO
		)
		var key := [patch, rng.randi() % meshes.size()]
		if not parts.has(key):
			parts[key] = []
		parts[key].append(Transform3D(turned, spot))
	for key: Array in parts:
		if meshes[key[1]] == null:
			continue
		var places: Array = parts[key]
		var own := places.map(
			func(_at: Transform3D) -> Color: return Color(rng.randf(), rng.randf(), 0)
		)
		var shown := [[meshes[key[1]], 0.0, make.radius_m]]
		if near > 0.0:
			shown = [[meshes[key[1]], 0.0, near], [simple[key[1]], near, make.radius_m]]
		for form: Array in shown:
			var show := MultiMeshInstance3D.new()
			show.multimesh = _sown(form[0], places, own)
			show.visibility_range_begin = form[1]
			show.visibility_range_end = form[2]
			show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(show)


static func _sown(mesh: Mesh, places: Array, own: Array) -> MultiMesh:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = mesh
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
		many.set_instance_custom_data(i, own[i])
	return many


## The places [x, z] of the plants of a field around the middle: rows "row_m"
## apart over "size_m" [along, across], a plant every "step_m" in them. The
## share "gone" is missing, whole patches of about "patch_m" as well as single
## plants: a field nobody has tended for long.
static func row_spots(rows: Dictionary, rng: RandomNumberGenerator) -> Array:
	var out := []
	var size := Vector2(float(rows.size_m[0]), float(rows.size_m[1]))
	var step := float(rows.step_m)
	var gone := float(rows.get("gone", 0.0))
	var patches := FastNoiseLite.new()
	patches.seed = rng.randi()
	patches.frequency = 1.0 / float(rows.get("patch_m", 8.0))
	var across := int(size.y / float(rows.row_m))
	for i in across + 1:
		var z := (float(i) - across / 2.0) * float(rows.row_m)
		for k in int(size.x / step) + 1:
			var x := k * step - size.x / 2.0
			var bare := gone * (1.0 + 2.5 * patches.get_noise_2d(x, z))
			var off := Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.12, 0.12)) * step
			if rng.randf() >= bare:
				out.append([x + off.x, z + off.y])
	return out


## Where the plant of the entry `at` stands, seen from `node`.
static func plant_spot(node: Node3D, at: Array, world: WorldData) -> Vector3:
	var spot := Vector3(float(at[0]), 0.0, float(at[1]))
	if at.size() > 2:
		spot.y = float(at[2])
		return spot
	var on := node.transform * spot
	spot.y = world.height_at(on.x, on.z) - node.position.y
	return spot


func _look(look: Dictionary, root: String) -> Material:
	if look.get("masonry", false):
		return RockKit.shared().object_material(RockKit.RUIN_PREFIX)
	if look.get("stonework", false):
		return RockKit.shared().stonework_material()
	if _is_glowing(look):
		return _glowing(look, root)
	if look.get("weathered", false):
		var worn_body := RockKit.shared().weathered_material(
			_texture(look, "albedo", root), _texture(look, "normal", root)
		)
		for key: String in ["map_m", "grain", "relief", "plain"]:
			if look.has(key):
				worn_body.set_shader_parameter(key, look[key])
		if look.has("second"):
			worn_body.set_shader_parameter("second_colour", Color.html(String(look.second)))
		return worn_body
	if look.get("cloth", false):
		var cloth := ShaderMaterial.new()
		cloth.shader = load(CLOTH)
		cloth.set_shader_parameter("albedo_map", _texture(look, "albedo", root))
		for key: String in ["roughness", "gain", "flies", "long_m", "behind_m"]:
			if look.has(key):
				cloth.set_shader_parameter(key, look[key])
		var motion := _texture(look, "motion", root)
		if motion != null:
			var grid: Array = look.motion_grid
			cloth.set_shader_parameter("motion_map", motion)
			cloth.set_shader_parameter("motion_grid", Vector2i(int(grid[0]), int(grid[1])))
			for key: String in ["motion_fps", "high_m"]:
				cloth.set_shader_parameter(key, float(look[key]))
		return cloth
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


static func _is_glowing(look: Dictionary) -> bool:
	return look.get("cave", false) or look.get("crystal", false)


## The rock of a cave, or the crystals in it.
func _glowing(look: Dictionary, root: String) -> Material:
	var out := ShaderMaterial.new()
	out.shader = load(CAVE if look.get("cave", false) else CRYSTAL)
	if look.get("cave", false):
		out.set_shader_parameter("albedo_height", _texture(look, "albedo", root))
		out.set_shader_parameter("normal_rough_ao", _texture(look, "normal", root))
		out.set_shader_parameter("tint", Color.html(String(look.get("tint", "#a0a8bc"))))
	for key: String in ["map_m", "gain"]:
		if look.has(key):
			out.set_shader_parameter(key, look[key])
	return out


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
	if not _trees.has(path):  # one mesh for all trees of a kind
		_trees[path] = meshes.map(TreeModels.merged_surfaces) + [_solid_of(meshes[1])]
	var node := Node3D.new()
	node.name = String(item.id)
	var tiers_m: Array = item.tiers_m
	for k in TIERS:
		var show := _part(_trees[path][k], _material(item, k, root))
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
		node.add_child(_solid(_trees[path][TIERS]))
	return node


func _part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.material_override = material
	return out


## The first surface (bark) as a solid that can be walked and climbed on.
func _solid(form: Shape3D) -> StaticBody3D:
	var shape := CollisionShape3D.new()
	shape.shape = form
	var body := StaticBody3D.new()
	body.add_child(shape)
	return body


## The bark of a tree's tier as a solid shape.
func _solid_of(mesh: Mesh) -> Shape3D:
	var bark := ArrayMesh.new()
	bark.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
	return bark.create_trimesh_shape()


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
