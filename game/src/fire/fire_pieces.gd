class_name FirePieces
extends Node3D
## The fuel pieces in one fire (09 §8): the first pieces_max of the given
## pieces (burn order) as item meshes standing in a ring, tilted
## piece_tilt_deg from upright toward the centre like a teepee: a piece of
## length L stands at radius max(piece_ring_m, L·sin(tilt)) so its tip
## reaches the centre. A
## char overlay (fire_char.gdshader) blackens each piece by its burned share
## and opens glowing cracks; past collapse_at burned a piece lies flat on
## the ground, sunk by collapse_drop_m (at most a quarter of its
## thickness). Nodes are reused while the list of items is the same.
## Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = [
	"pieces_max",
	"piece_ring_m",
	"piece_tilt_deg",
	"collapse_at",
	"collapse_drop_m",
	"char_colour",
	"char_glow",
]
const SHADER := preload("res://shaders/fire_char.gdshader")
const NOISE_PX := 128
const NOISE_SEED := 47

static var _overlay: ShaderMaterial

## One holder per shown piece (its visual is the only child).
var slots: Array[Node3D] = []
## Burned share (0..1) per shown piece.
var burned: PackedFloat32Array = []
## Length and thickness (m) of the piece in each slot.
var lengths: PackedFloat32Array = []
var thicknesses: PackedFloat32Array = []

var _cfg := {}
var _defs: Array = []


## Uses the "fire_fx" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	return true


## Shows `pieces`: [[ItemDef, share left 0..1], …] in burn order.
func show_pieces(pieces: Array) -> void:
	var shown := pieces.slice(0, int(_cfg.pieces_max))
	var defs := shown.map(func(p: Array) -> ItemDef: return p[0])
	if defs != _defs:
		_rebuild(defs)
	burned.resize(shown.size())
	for i in shown.size():
		burned[i] = clampf(1.0 - float(shown[i][1]), 0.0, 1.0)
		_place(i, shown.size())
		for m: MeshInstance3D in _meshes(slots[i]):
			m.set_instance_shader_parameter("char_amount", burned[i])


## Whether the piece in slot `i` has collapsed.
func collapsed(i: int) -> bool:
	return burned[i] >= float(_cfg.collapse_at)


func _rebuild(defs: Array) -> void:
	for s in slots:
		s.queue_free()
	slots.clear()
	lengths.clear()
	thicknesses.clear()
	_defs = defs
	for def: ItemDef in defs:
		var holder := Node3D.new()
		var visual := WorldItem.visual_of(def, slots.size())
		var size := _stand_up(visual)
		lengths.append(size.y)
		thicknesses.append(minf(size.x, size.z))
		holder.add_child(visual)
		for m: MeshInstance3D in _meshes(holder):
			m.material_overlay = _shared_overlay(_cfg)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		FireGround.to_fx_layer(holder, FireGround.piece_layer_mask())
		add_child(holder)
		slots.append(holder)


## Slot `i` of `n`: base on the ring, its up axis tilted toward the centre;
## collapsed: lying flat toward the centre on the ground, sunk.
func _place(i: int, n: int) -> void:
	var a := TAU * i / maxi(n, 1)
	var out := Vector3(cos(a), 0.0, sin(a))
	var tilt := deg_to_rad(float(_cfg.piece_tilt_deg))
	var ring := maxf(float(_cfg.piece_ring_m), lengths[i] * sin(tilt))
	var y := 0.0
	if collapsed(i):
		tilt = PI * 0.5
		y = thicknesses[i] * 0.5 - minf(float(_cfg.collapse_drop_m), thicknesses[i] * 0.25)
	var up := Vector3.UP * cos(tilt) - out * sin(tilt)
	var side := Vector3(-out.z, 0.0, out.x)
	var fwd := side.cross(up).normalized()
	slots[i].transform = Transform3D(Basis(side, up, fwd), out * ring + Vector3.UP * y)


## Turns `visual` so its longest side points up and its lower end sits at
## the origin, centred on the other two axes; returns its size then.
static func _stand_up(visual: Node3D) -> Vector3:
	var box := WorldItem.bounds_of(visual)
	var k := box.size.max_axis_index()
	if k == Vector3.AXIS_X:
		visual.rotate_z(PI * 0.5)
	elif k == Vector3.AXIS_Z:
		visual.rotate_x(-PI * 0.5)
	box = WorldItem.bounds_of(visual)
	visual.position -= Vector3(box.get_center().x, box.position.y, box.get_center().z)
	return box.size


static func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		out.append(root)
	for m in root.find_children("*", "MeshInstance3D", true, false):
		out.append(m as MeshInstance3D)
	return out


static func _shared_overlay(cfg: Dictionary) -> ShaderMaterial:
	if _overlay != null:
		return _overlay
	_overlay = ShaderMaterial.new()
	_overlay.shader = SHADER
	var c := Color.from_string(str(cfg.char_colour), Color.ORANGE_RED)
	_overlay.set_shader_parameter("crack_colour", Vector3(c.r, c.g, c.b))
	_overlay.set_shader_parameter("glow", float(cfg.char_glow))
	var tex := NoiseTexture2D.new()
	tex.width = NOISE_PX
	tex.height = NOISE_PX
	tex.seamless = true
	var noise := FastNoiseLite.new()
	noise.seed = NOISE_SEED
	tex.noise = noise
	_overlay.set_shader_parameter("noise", tex)
	return _overlay
