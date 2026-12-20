class_name Stumps
extends Node3D
## The stumps of felled trees (06 §A5.5, §A5.8; 22 "Stumps"): one MultiMesh
## per tree chunk, species and stump variant. The stump meshes have unit
## radius and stand on y = 0; each instance is scaled in x and z by the
## tree's trunk radius and turned by its record yaw. Wall: the species'
## bark texture; top: cut wood. Without stump models (sample content) a
## plain cylinder stands in. Stumps are permanent.

const MODEL_DIR := "assets/models/stumps"
const MODEL := "stump_stump_%d.glb"
const BARK := "assets/textures/trees/tree_%s_bark_ah.png"
const MAX_VARIANTS := 8
const STAND_IN_HEIGHT_M := 0.3
const BARK_COLOR := Color(0.33, 0.27, 0.21)
const CUT_COLOR := Color(0.72, 0.58, 0.4)

var _world: WorldData
var _root := ""
var _meshes: Array[Mesh] = []
## species -> bark material
var _bark := {}
var _cut: StandardMaterial3D
## tree id -> group key
var _ids := {}
## group key -> {"node": MultiMeshInstance3D, "xforms": Array[Transform3D]}
var _groups := {}


## Uses the ground of `world` and the stump models and bark textures under
## the content root `root`.
func setup(world: WorldData, root: String) -> void:
	_world = world
	_root = root
	_meshes.clear()
	for n in range(1, MAX_VARIANTS + 1):
		var path := root.path_join(MODEL_DIR).path_join(MODEL % n)
		if not ResourceLoader.exists(path):
			break
		var node := (load(path) as PackedScene).instantiate()
		var found := node.find_children("*", "MeshInstance3D", true, false)
		if not found.is_empty():
			_meshes.append((found[0] as MeshInstance3D).mesh)
		node.free()
	if _meshes.is_empty():
		var stand_in := CylinderMesh.new()
		stand_in.top_radius = 1.0
		stand_in.bottom_radius = 1.0
		stand_in.height = STAND_IN_HEIGHT_M
		var flat := ArrayMesh.new()
		var arrays := stand_in.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for k in verts.size():
			verts[k].y += STAND_IN_HEIGHT_M / 2.0  # stands on y = 0
		arrays[Mesh.ARRAY_VERTEX] = verts
		flat.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_meshes.append(flat)
	_cut = StandardMaterial3D.new()
	_cut.albedo_color = CUT_COLOR


## Draws the stump of tree `id` at map position `map` with record `yaw`,
## trunk radius `radius_m` and `species`; a tree already drawn is skipped.
func add(id: int, map: Vector2, yaw: float, radius_m: float, species: StringName) -> void:
	if _ids.has(id) or _world == null:
		return
	var ci := id >> TreeField.RECORD_BITS
	var i := id & ((1 << TreeField.RECORD_BITS) - 1)
	var variant := TreeField.record_hash(ci, i) % _meshes.size()
	var key := "%d:%s:%d" % [ci, species, variant]
	var at := _world.map_to_world(Vector3(map.x, 0.0, map.y))
	at.y = _world.height_at(at.x, at.z)
	var xform := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(radius_m, 1.0, radius_m)), at)
	if not _groups.has(key):
		_groups[key] = {"node": _new_group(key, species, variant), "xforms": []}
	var g: Dictionary = _groups[key]
	(g.xforms as Array).append(xform)
	_ids[id] = key
	var mm := (g.node as MultiMeshInstance3D).multimesh
	mm.instance_count = (g.xforms as Array).size()
	for k in mm.instance_count:
		mm.set_instance_transform(k, g.xforms[k])


## True when tree `id` has a stump drawn.
func has(id: int) -> bool:
	return _ids.has(id)


## The number of stumps drawn.
func count() -> int:
	return _ids.size()


## group key ("chunk index:species:variant") -> instances, for tests and
## the perf overlay.
func groups() -> Dictionary:
	var out := {}
	for key: String in _groups:
		out[key] = (_groups[key].xforms as Array).size()
	return out


## The instance transforms of group `key` (engine space).
func transforms(key: String) -> Array:
	return (_groups[key].xforms as Array).duplicate() if _groups.has(key) else []


func _new_group(key: String, species: StringName, variant: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var node := MultiMeshInstance3D.new()
	node.name = "Stumps_" + key.replace(":", "_")
	node.multimesh = mm
	add_child(node)
	_apply_materials(node, _meshes[variant], species)
	return node


func _apply_materials(node: MultiMeshInstance3D, mesh: Mesh, species: StringName) -> void:
	# A MultiMeshInstance3D has no per-surface override: the materials go on
	# a per-group copy of the mesh (surface 0 bark, surface 1 cut).
	var own := mesh.duplicate() as Mesh
	own.surface_set_material(0, _bark_of(species))
	if own.get_surface_count() > 1:
		own.surface_set_material(1, _cut)
	node.multimesh.mesh = own


func _bark_of(species: StringName) -> StandardMaterial3D:
	if not _bark.has(species):
		var m := StandardMaterial3D.new()
		var path := _root.path_join(BARK % species)
		if ResourceLoader.exists(path):
			m.albedo_texture = load(path)
		else:
			m.albedo_color = BARK_COLOR
		_bark[species] = m
	return _bark[species]
