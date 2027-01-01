class_name SolidShape
extends RefCounted
## Solid shapes made from meshes. The engine keeps a search tree of all
## triangles on a mesh once it was asked for a shape, about 180 bytes each, for
## as long as the mesh lives. A copy is asked instead and goes at once.


## The shape of all triangles of `mesh`; null without any.
static func of(mesh: Mesh) -> ConcavePolygonShape3D:
	return (mesh.duplicate() as Mesh).create_trimesh_shape()
