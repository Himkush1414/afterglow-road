class_name RockKit
extends RefCounted
## Meshes, collision shapes and the material of rock objects (cliff faces,
## boulders), shared by all regions. Meshes come from
## <content>/assets/models/rocks/rock_<type>.glb; when one is missing (the
## sample content) a primitive slab of a cliff face's size stands in. The
## material uses the terrain's steepest slope layer (rock), so cliffs and
## rocky ground match.

const MODEL_DIR := "assets/models/rocks"
const MODEL_PREFIX := "rock_"
const SHADER := "res://shaders/rock.gdshader"
const CRAG_SHADER := "res://shaders/crag.gdshader"
const RUIN_SHADER := "res://shaders/ruin.gdshader"
const STONEWORK_SHADER := "res://shaders/stonework.gdshader"
const WEATHERED_SHADER := "res://shaders/weathered.gdshader"
## Types of this name are broken walls and houses.
const RUIN_PREFIX := "ruin_"
## The terrain layer whose moss grows on rocks.
const MOSS_LAYER := "moss"
## Stand-in slab: a cliff face's size (05 §5.1), base at y 0, facing +Z.
const STAND_IN_M := Vector3(8.0, 6.0, 0.6)
## A face stands this far off the slope along its normal, so the terrain's
## own curvature between texel centres does not swallow it.
const FACE_LIFT_M := 0.4

static var _shared: RockKit
## Terrain layer -> its textures (layer_maps).
static var _maps := {}

var _meshes := {}
var _shapes := {}
var _material: ShaderMaterial
var _crag_material: ShaderMaterial
var _ruin_material: ShaderMaterial
var _stonework_material: ShaderMaterial
var _weathered: Array[ShaderMaterial] = []


static func shared() -> RockKit:
	if _shared == null:
		_shared = RockKit.new()
	return _shared


func mesh(type_id: String) -> Mesh:
	if not _meshes.has(type_id):
		_meshes[type_id] = _load_mesh(type_id)
	return _meshes[type_id]


func shape(type_id: String) -> Shape3D:
	if not _shapes.has(type_id):
		_shapes[type_id] = mesh(type_id).create_trimesh_shape()
	return _shapes[type_id]


func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load(SHADER)
		var slopes: Array = ContentDB.tuning("terrain").get("slope_layers", [])
		var layer: String = slopes[-1].layer if not slopes.is_empty() else ""
		var maps := layer_maps(layer)
		_material.set_shader_parameter("textured", not maps.is_empty())
		if not maps.is_empty():
			_material.set_shader_parameter("albedo_height", maps[0])
			_material.set_shader_parameter("normal_rough_ao", maps[1])
	return _material


## The material of large rocks (crag.gdshader), with the same rock texture.
func crag_material() -> ShaderMaterial:
	if _crag_material == null:
		_crag_material = _mossy_rock(CRAG_SHADER)
	var lean: bool = Quality.current.get("texture_set", "") == "lo"
	_crag_material.set_shader_parameter("single_axis", lean)
	return _crag_material


## The material a large object of this type is drawn with.
func object_material(type_id: String) -> ShaderMaterial:
	if not type_id.begins_with(RUIN_PREFIX):
		return crag_material()
	if _ruin_material == null:
		_ruin_material = _mossy_rock(RUIN_SHADER)
	return _ruin_material


## The material of very large buildings.
func stonework_material() -> ShaderMaterial:
	if _stonework_material == null:
		_stonework_material = _mossy_rock(STONEWORK_SHADER)
	return _stonework_material


## A new material for a large weathered body: `surface` and `relief` are its
## two pictures (colour and height; normal, roughness and hollows).
func weathered_material(surface: Texture2D, relief: Texture2D) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = load(WEATHERED_SHADER)
	out.set_shader_parameter("albedo_height", surface)
	out.set_shader_parameter("normal_rough_ao", relief)
	var moss := layer_maps(MOSS_LAYER)
	out.set_shader_parameter("mossy", not moss.is_empty())
	if not moss.is_empty():
		out.set_shader_parameter("moss_ah", moss[0])
	_weathered.append(out)
	return out


func _mossy_rock(shader: String) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = load(shader)
	for p: String in ["textured", "albedo_height", "normal_rough_ao"]:
		out.set_shader_parameter(p, material().get_shader_parameter(p))
	var moss := layer_maps(MOSS_LAYER)
	out.set_shader_parameter("mossy", not moss.is_empty())
	if not moss.is_empty():
		out.set_shader_parameter("moss_ah", moss[0])
	return out


## How wet the weather makes the rocks, 0..1.
func set_wetness(value: float) -> void:
	var all := [crag_material(), object_material(RUIN_PREFIX), stonework_material()] + _weathered
	for m: ShaderMaterial in all:
		m.set_shader_parameter("wetness", clampf(value, 0.0, 1.0))


## The two textures of a terrain layer [albedo and height; normal, roughness
## and occlusion], or [] when the content has none.
static func layer_maps(layer: String) -> Array[ImageTexture]:
	if not _maps.has(layer):
		var base := (
			"%s/%s/%s%s" % [ContentDB.root, Terrain.TEXTURE_DIR, Terrain.TEXTURE_PREFIX, layer]
		)
		var found: Array[ImageTexture] = []
		if layer != "" and ResourceLoader.exists(base + "_ah.png"):
			if ResourceLoader.exists(base + "_nra.png"):
				found = [_mipmapped(base + "_ah.png"), _mipmapped(base + "_nra.png")]
		_maps[layer] = found
	return _maps[layer]


static func model_path(type_id: String) -> String:
	return "%s/%s/%s%s.glb" % [ContentDB.root, MODEL_DIR, MODEL_PREFIX, type_id]


func _load_mesh(type_id: String) -> Mesh:
	var path := model_path(type_id)
	if ResourceLoader.exists(path):
		var scene := (load(path) as PackedScene).instantiate()
		var found := _first_mesh(scene)
		scene.free()
		if found != null:
			return found
		Log.error("rocks", "%s has no mesh" % path)
	return _stand_in()


static func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var m := _first_mesh(child)
		if m != null:
			return m
	return null


static func _stand_in() -> Mesh:
	var box := BoxMesh.new()
	box.size = STAND_IN_M
	var st := SurfaceTool.new()
	st.create_from(box, 0)
	var shifted := st.commit_to_arrays()
	var verts: PackedVector3Array = shifted[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] += Vector3(0.0, STAND_IN_M.y * 0.5, 0.0)
	shifted[Mesh.ARRAY_VERTEX] = verts
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shifted)
	return out


static func _mipmapped(path: String) -> ImageTexture:
	var img := (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
