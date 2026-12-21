class_name ItemLook
extends RefCounted
## The materials of item models. The importer gives every surface a plain
## material and leaves the first one without its vertex colours (white wood):
## here each surface shows its vertex colours with the roughness and metal of
## its surface name (the part's "surface" in the item recipe).

## surface name -> [roughness, metallic]; others keep DEFAULT.
const SURFACES := {
	"wood": [0.85, 0.0],
	"stone": [0.9, 0.0],
	"metal": [0.42, 0.85],
	"cloth": [0.95, 0.0],
	"earth": [1.0, 0.0],
	"plant": [0.85, 0.0],
	"paper": [0.9, 0.0],
	"flesh": [0.55, 0.0],
	"plastic": [0.4, 0.0],
}
const DEFAULT := [0.8, 0.0]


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
	return root


## The ArrayMeshes shown at or below `root`.
static func meshes(root: Node3D) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for n: Node in [root] + root.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh is ArrayMesh:
			out.append((n as MeshInstance3D).mesh)
	return out
