class_name ItemLook
extends RefCounted
## The materials of item models. The importer gives every surface a plain
## material and leaves the first one without its vertex colours (white wood):
## here each surface shows its vertex colours with the roughness and metal of
## its surface name (the part's "surface" in the item recipe).

## surface name -> [roughness, metallic]; others keep DEFAULT.
const SURFACES := {
	"wood": [0.85, 0.0],
	"bark": [0.95, 0.0],
	"stone": [0.9, 0.0],
	"cement": [0.88, 0.0],
	"metal": [0.45, 0.6],
	"cloth": [0.95, 0.0],
	"earth": [1.0, 0.0],
	"plant": [0.85, 0.0],
	"paper": [0.9, 0.0],
	"flesh": [0.55, 0.0],
	"plastic": [0.4, 0.0],
	"glass": [0.08, 0.0],
}
const DEFAULT := [0.8, 0.0]
## surface name -> how much of what is behind it a surface hides.
const CLEAR := {"glass": 0.34}
## surface name -> [texture for models with UV, the light that makes up for
## what it takes away]: the grain only darkens; bark is that of a tree.
const TEXTURES := {
	"wood": ["assets/textures/wood/wood_grain.png", 1.12],
	"bark": ["assets/textures/trees/tree_oak_bark_ah.png", 1.1],
	"cement": ["assets/textures/stone/cement.png", 1.15],
	"metal": ["assets/textures/metal/forged.png", 1.2],
}
## surface name -> metres one repeat of its texture covers in the world, for
## surfaces without UV; it runs on from one piece of a building to the next.
const WORLD_M := {"cement": 1.7}
## The same on the item itself, which carries its texture along. The alpha of
## such a texture is how rough the surface is.
const ITEM_M := {"metal": 0.24}
## Held items and hands are drawn this much nearer in depth (their size and
## place on the screen stay), so solid things close by do not cut them.
const VIEW_DEPTH := 0.3
const VIEW_META := &"in_view"


## Gives every mesh at or below `root` its look and returns `root`. Imported
## materials are shared, so each is changed once.
static func apply(root: Node3D) -> Node3D:
	for mesh in meshes(root):
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as StandardMaterial3D
			var coloured := mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR != 0
			if mat == null or not coloured or mat.albedo_texture != null:
				continue
			var look: Array = SURFACES.get(mat.resource_name, DEFAULT)
			mat.vertex_color_use_as_albedo = true
			mat.albedo_color = Color.WHITE
			mat.roughness = look[0]
			mat.metallic = look[1]
			if CLEAR.has(mat.resource_name):
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color.a = CLEAR[mat.resource_name]
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			if ITEM_M.has(mat.resource_name):
				_add_texture(mat)
				mat.uv1_triplanar = true
				mat.uv1_scale = Vector3.ONE / float(ITEM_M[mat.resource_name])
				if mat.albedo_texture != null:
					mat.roughness = 1.0
					mat.roughness_texture = mat.albedo_texture
					mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
			elif mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_TEX_UV != 0:
				_add_texture(mat)
			elif WORLD_M.has(mat.resource_name):
				_add_texture(mat)
				mat.uv1_triplanar = true
				mat.uv1_world_triplanar = true
				mat.uv1_triplanar_sharpness = 8.0
				mat.uv1_scale = Vector3.ONE / float(WORLD_M[mat.resource_name])
	return root


static func _add_texture(mat: StandardMaterial3D) -> void:
	var its: Array = TEXTURES.get(mat.resource_name, [])
	if its.is_empty():
		return
	var path := "%s/%s" % [ContentDB.root, its[0]]
	if not ResourceLoader.exists(path):
		return
	mat.albedo_texture = load(path)
	mat.albedo_color = Color(its[1], its[1], its[1])
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## Draws `item` in front of solid things near it, for as long as it exists:
## its surfaces get other materials, so items on the ground are left alone.
static func in_view(item: Node3D) -> void:
	for n: Node in [item] + item.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.get_active_material(i) as BaseMaterial3D
			if src == null:
				continue
			m.set_surface_override_material(i, _view_material(src))


## The in-view copy of `src`, one for all items that use it. It lives as long
## as `src`: the renderer still asks for it just after an item is freed.
static func _view_material(src: BaseMaterial3D) -> BaseMaterial3D:
	if src.use_z_clip_scale:
		return src
	if src.has_meta(VIEW_META):
		return src.get_meta(VIEW_META)
	var own := src.duplicate() as BaseMaterial3D
	own.use_z_clip_scale = true
	own.z_clip_scale = VIEW_DEPTH
	src.set_meta(VIEW_META, own)
	return own


## The ArrayMeshes shown at or below `root`.
static func meshes(root: Node3D) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for n: Node in [root] + root.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh is ArrayMesh:
			out.append((n as MeshInstance3D).mesh)
	return out
