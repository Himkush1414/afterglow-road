class_name WeaponLook
extends Node3D
## The moving parts of a held bow or sling (PlayerWeapons): a string that
## bends to the drawing hand with the arrow on it, or the whole sling turning
## about the hand, faster the further it is drawn. A child of the held
## visual, in the frame of its grip: +Y along the handle, +X ahead. Numbers:
## the "look" object of the item's "weapon".

const STRING_SURFACE := "string"
const STRING_SIDES := 5
## A limb bends little near the handle and more toward its tip.
const BEND_POWER := 2.0
## How much nearer the tips come to each other than they come back.
const SHORTER := 0.45

## How far the drawing hand is behind the handle, metres (0: no string).
var pull_m := 0.0

var _look := {}
var _held: Node3D
## The bow's parts with a blend shape of the drawn bow.
var _limbs: Array[MeshInstance3D] = []
## Child of the held visual -> its transform at rest (what a sling turns).
var _parts := {}
var _ammo: Node3D
var _ammo_def: ItemDef
var _ammo_len := 0.0
var _strings: Array[MeshInstance3D] = []
var _angle := 0.0


## Adds the parts to the held visual `held`; `ammo` is what it shoots.
func setup(held: Node3D, look: Dictionary, ammo: ItemDef) -> void:
	_look = look
	_held = held
	for c in held.get_children():
		if c is Node3D:
			_parts[c] = (c as Node3D).transform
	name = "WeaponLook"
	held.add_child(self)
	load_ammo(ammo)
	if look.has("tip"):
		_hide_string()
		for i in 2:
			var m := MeshInstance3D.new()
			m.mesh = _string_mesh(float(look.string_r), Color.html(look.string_colour))
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ItemLook.in_view(m)
			add_child(m)
			_strings.append(m)
	if look.has("bend_m"):
		_bend_limbs()
	show_draw(0.0, false, 0.0)


## Shows `ammo` from now on (null: nothing).
func load_ammo(ammo: ItemDef) -> void:
	if ammo == _ammo_def:
		return
	_ammo_def = ammo
	if _ammo != null:
		_ammo.queue_free()
		_ammo = null
	if ammo != null:
		_ammo = WorldItem.visual_of(ammo)
		add_child(_ammo)
		_ammo_len = WorldItem.bounds_of(_ammo).size.y
		ItemLook.in_view(_ammo)
		_ammo.visible = false


## Shows it drawn `share` (0..1); `loaded`: with a piece of ammunition.
## `delta`: seconds since the last call.
func show_draw(share: float, loaded: bool, delta: float) -> void:
	if _ammo != null:
		_ammo.visible = loaded
	if _look.has("tip"):
		pull_m = lerpf(float(_look.pull_m[0]), float(_look.pull_m[1]), share)
		var nock := Vector3(-pull_m, 0.0, 0.0)
		var tip := Vector3(float(_look.tip[0]), float(_look.tip[1]), 0.0)
		tip = bent(tip, tip.y, float(_look.get("bend_m", 0.0)) * share)
		for m in _limbs:
			m.set_blend_shape_value(0, share)
		_stretch(_strings[0], tip, nock)
		_stretch(_strings[1], Vector3(tip.x, -tip.y, 0.0), nock)
		if _ammo != null:
			# the item points along its +Y
			_ammo.basis = Basis(Vector3.BACK, -PI * 0.5)
			_ammo.position = nock + Vector3(_ammo_len * 0.5, 0.012, 0.0)
	elif _look.has("turn_hz"):
		if share > 0.0:
			_angle = fposmod(_angle + TAU * float(_look.turn_hz) * sqrt(share) * delta, TAU)
		else:
			_angle = lerp_angle(_angle, 0.0, minf(delta * 8.0, 1.0))
		var turn := Transform3D(Basis(Vector3.RIGHT, _angle), Vector3.ZERO)
		transform = turn
		for c: Node3D in _parts:
			c.transform = turn * (_parts[c] as Transform3D)
		if _ammo != null:
			_ammo.position = Vector3(0.0, -float(_look.pouch_m), 0.0)


## Where the point `p` of a bow with tips `tip_y` from the handle is when the
## tips are drawn back by `bend` metres.
static func bent(p: Vector3, tip_y: float, bend: float) -> Vector3:
	var t := pow(absf(p.y) / tip_y, BEND_POWER)
	return p - Vector3(bend * t, bend * SHORTER * t * signf(p.y), 0.0)


## Gives the bow's meshes a blend shape of the bow drawn as far as it goes.
func _bend_limbs() -> void:
	for n: Node in [_held] + _held.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m == null or not m.mesh is ArrayMesh or m in _strings or is_ancestor_of(m):
			continue
		var over: Array[Material] = []
		for i in m.mesh.get_surface_count():
			over.append(m.get_surface_override_material(i))
		m.mesh = bent_mesh(m.mesh as ArrayMesh, float(_look.tip[1]), float(_look.bend_m))
		for i in over.size():
			m.set_surface_override_material(i, over[i])
		_limbs.append(m)


## `mesh` with the blend shape "drawn".
static func bent_mesh(mesh: ArrayMesh, tip_y: float, bend: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.add_blend_shape(&"drawn")
	out.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var points := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		for k in points.size():
			points[k] = bent(points[k], tip_y, bend)
		var shape := []
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX] = points
		shape[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
		shape[Mesh.ARRAY_TANGENT] = arrays[Mesh.ARRAY_TANGENT]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [shape])
		out.surface_set_material(i, mesh.surface_get_material(i))
	return out


## The model's own string gives way to the moving one.
func _hide_string() -> void:
	var none := StandardMaterial3D.new()
	none.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	none.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	for n: Node in [_held] + _held.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(i)
			if mat != null and mat.resource_name == STRING_SURFACE:
				m.set_surface_override_material(i, none)


## A thread of length 1 along +Y from its origin.
static func _string_mesh(r: float, colour: Color) -> Mesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 1.0
	c.radial_segments = STRING_SIDES
	c.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.9
	c.material = mat
	return c


static func _stretch(m: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var way := to - from
	m.basis = Projectile.heading(way) * Basis.from_scale(Vector3(1.0, way.length(), 1.0))
	m.position = (from + to) * 0.5
