class_name PlantMeshes
extends RefCounted
## The meshes and materials of a ground-cover field (GrassField): plants of
## real blades, litter, or models with the atlas.

const MODEL_DIR := "assets/models/ground_cover"
const TEXTURE_DIR := "assets/textures/ground_cover"
const CATEGORY := "ground_cover"
const SHADER := "res://shaders/grass.gdshader"
## Shader parameters taken from the "shader" object of the "grass" tuning.
const SHADER_KEYS := [
	"lean_base",
	"lean_per_ms",
	"flutter_m",
	"flutter_hz",
	"fade_band",
	"bend_push",
	"alpha_cut",
	"widen_per_m"
]

var errors: PackedStringArray = []
## The field's tuning group and seed.
var cfg := {}
var seed_value := 0
var radius_m := 48.0
## The ground's colour from afar over the whole map, for the plants' feet, and
## the map's offset and size (m).
var ground_texture: Texture2D
var ground_map := Vector2.ZERO


## One mesh per entry of `draws` from the content's ground-cover models at level of detail `lod`
## ("hi" or "lo"), each given a grass.gdshader material with the atlas of `texture_set` and the
## "shader" numbers of the tuning; null for a draw whose model is missing (with an error). A type
## with several variants uses <type>_<n>, n from 1.
func load_all(draws: Array, root: String, lod: String, texture_set: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var atlas_path := root.path_join(TEXTURE_DIR).path_join(texture_set).path_join(
		CATEGORY + "_ca.png"
	)
	var atlas: Texture2D = load(atlas_path) if ResourceLoader.exists(atlas_path) else null
	var shader: Shader = load(SHADER)
	for d: Array in draws:
		var types: Dictionary = cfg.types
		var litter: Dictionary = types[d[0]].get("litter", {})
		if not litter.is_empty():
			out.append(_litter_mesh(litter, int(d[1]), shader))
			continue
		var blades: Dictionary = types[d[0]].get("blades", {})
		if not blades.is_empty():
			out.append(_blade_mesh(blades, int(d[1]), shader, 3 if lod == "hi" else 2))
			continue
		if atlas == null and not errors.has("%s: missing" % atlas_path):
			errors.append("%s: missing" % atlas_path)
		var stem: String = (
			d[0] if int(types[d[0]].variants) == 1 else "%s_%d" % [d[0], int(d[1]) + 1]
		)
		var path := root.path_join(MODEL_DIR).path_join("%s_%s_%s.glb" % [CATEGORY, stem, lod])
		if not ResourceLoader.exists(path):
			errors.append("%s: missing" % path)
			out.append(null)
			continue
		var node := (load(path) as PackedScene).instantiate()
		var found := node.find_children("*", "MeshInstance3D", true, false)
		var mesh: Mesh = (found[0] as MeshInstance3D).mesh if not found.is_empty() else null
		node.free()
		if mesh == null:
			errors.append("%s: no mesh" % path)
			out.append(null)
			continue
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("use_texture", atlas != null)
		mat.set_shader_parameter("albedo_tex", atlas)
		mat.set_shader_parameter("blade_height_m", maxf(mesh.get_aabb().end.y, 0.01))
		var tint: Array = types[d[0]].get("tint", [1, 1, 1])
		mat.set_shader_parameter("tint", Vector3(float(tint[0]), float(tint[1]), float(tint[2])))
		_shader_numbers(mat)
		mesh.surface_set_material(0, mat)
		out.append(mesh)
	return out


## For each mesh of `near` (made by load_all from the same `draws`) the one
## for cells far away, with the same material; the near one again for plants
## that have no simpler form.
func far_of(draws: Array, near: Array[Mesh]) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for d in near.size():
		var blades: Dictionary = cfg.types[draws[d][0]].get("blades", {})
		if blades.is_empty() or near[d] == null:
			out.append(near[d])
			continue
		var mesh := GrassBlades.mesh(blades, seed_value * 31 + int(draws[d][1]), 2, true)
		mesh.surface_set_material(0, near[d].surface_get_material(0))
		out.append(mesh)
	return out


func _shader_numbers(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("radius_m", radius_m)
	var params: Dictionary = cfg.get("shader", {})
	for key: String in SHADER_KEYS:
		if params.has(key):
			mat.set_shader_parameter(key, float(params[key]))
	if ground_texture != null and params.has("ground_share"):
		var share: Array = params.ground_share
		mat.set_shader_parameter("ground_tex", ground_texture)
		mat.set_shader_parameter("ground_map", ground_map)
		mat.set_shader_parameter("ground_share", Vector3(share[0], share[1], share[2]))


## Variant `variant` of a plant of real blades, coloured without a texture.
func _blade_mesh(blades: Dictionary, variant: int, shader: Shader, segments: int) -> Mesh:
	var mesh := GrassBlades.mesh(blades, seed_value * 31 + variant, segments)
	var mat := _plain_material(blades, shader)
	for key: String in ["head_colour", "centre_colour"]:
		if blades.has(key):
			mat.set_shader_parameter(key, Color.html(blades[key]))
	mat.set_shader_parameter("blade_height_m", float(blades.height_m[1]))
	_shader_numbers(mat)
	mesh.surface_set_material(0, mat)
	return mesh


## Variant `variant` of a patch of stones, twigs or leaves.
func _litter_mesh(litter: Dictionary, variant: int, shader: Shader) -> Mesh:
	var mesh := GroundLitter.mesh(litter, seed_value * 31 + variant)
	var mat := _plain_material(litter, shader)
	mat.set_shader_parameter("solid", String(litter.kind) != "leaves")
	mat.set_shader_parameter("facets", float(litter.get("facets", 0.0)))
	mat.set_shader_parameter("blade_height_m", float(litter.size_m[1]))
	_shader_numbers(mat)
	mesh.surface_set_material(0, mat)
	return mesh


## A material without a texture that mixes the two colours of `look`.
static func _plain_material(look: Dictionary, shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("blades", true)
	mat.set_shader_parameter("colour", Color.html(look.colour))
	mat.set_shader_parameter("colour_dry", Color.html(look.dry_colour))
	return mat
