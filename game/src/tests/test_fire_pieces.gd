extends TestCase
## Fuel pieces in a fire (09 §8) with made-up items and numbers: the first
## pieces_max shown, nodes reused while the items stay the same, char per
## piece, leaning vs collapsed, longest side stood up.

const CFG := {
	"pieces_max": 3,
	"piece_ring_m": 0.2,
	"piece_tilt_deg": 30.0,
	"collapse_at": 0.7,
	"collapse_drop_m": 0.05,
	"char_colour": "#FF6020",
	"char_glow": 2.0,
}

var _nodes: Array[Node] = []
var _stick := ItemDef.new()
var _log := ItemDef.new()


func before_each() -> void:
	_stick.id = &"twig"
	_log.id = &"block"


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _pieces() -> FirePieces:
	var p := FirePieces.new()
	_nodes.append(p)
	check(p.setup(CFG), "setup")
	return p


func test_shows_the_first_pieces_and_reuses_nodes() -> void:
	var p := _pieces()
	p.show_pieces([])
	check_eq(p.slots.size(), 0, "nothing to show")
	p.show_pieces([[_stick, 1.0], [_stick, 1.0], [_log, 1.0], [_log, 1.0]])
	check_eq(p.slots.size(), 3, "at most pieces_max")
	var first := p.slots[0]
	p.show_pieces([[_stick, 0.5], [_stick, 1.0], [_log, 1.0], [_log, 1.0]])
	check(p.slots[0] == first, "same items: nodes reused")
	check_near(p.burned[0], 0.5, 1e-6, "burned share")
	var mesh := FirePieces._meshes(p.slots[0])[0]
	check_near(float(mesh.get_instance_shader_parameter("char_amount")), 0.5, 1e-6, "char")
	check(mesh.material_overlay is ShaderMaterial, "char overlay")
	check_eq(mesh.layers, FireGround.piece_layer_mask(), "on the piece layer")
	p.show_pieces([[_stick, 1.0], [_log, 1.0]])
	check_eq(p.slots.size(), 2, "the first piece burned away: rebuilt")
	check(not FirePieces.new().setup({}), "missing keys refused")


func test_lean_then_collapse() -> void:
	var p := _pieces()
	p.show_pieces([[_stick, 1.0], [_stick, 0.35], [_stick, 0.25]])
	var up0 := p.slots[0].transform.basis.y
	check_near(rad_to_deg(up0.angle_to(Vector3.UP)), 30.0, 1e-3, "leans 30 degrees")
	var base0 := p.slots[0].position
	check_near(Vector2(base0.x, base0.z).length(), 0.2, 1e-6, "short piece: the smallest ring")
	check(up0.dot(-base0.normalized()) > 0.0, "leans toward the centre")
	check(not p.collapsed(1), "65 % burned: still standing")
	check(p.collapsed(2), "75 % burned: collapsed")
	var up2 := p.slots[2].transform.basis.y
	check_near(up2.y, 0.0, 1e-6, "lies flat")
	var t2 := p.thicknesses[2]
	check_near(p.slots[2].position.y, t2 * 0.5 - minf(0.05, t2 * 0.25), 1e-6, "on the ground, sunk")
	check(p.slots[2].position.y > 0.0, "never buried")
	var long := ItemDef.new()
	long.id = &"pole"
	var q := FirePieces.new()
	_nodes.append(q)
	var no_min := CFG.duplicate()
	no_min.piece_ring_m = 0.0
	check(q.setup(no_min), "setup without a smallest ring")
	q.show_pieces([[long, 1.0]])
	var mi := FirePieces._meshes(q.slots[0])[0]
	var length := q.lengths[0]
	var base := q.slots[0].position
	check_near(
		Vector2(base.x, base.z).length(), length * sin(deg_to_rad(30.0)), 1e-5, "tip at the centre"
	)
	check(mi != null, "a visual")


func test_longest_side_stands_up() -> void:
	var mi := MeshInstance3D.new()
	_nodes.append(mi)
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 0.1, 0.2)
	mi.mesh = box
	var size := FirePieces._stand_up(mi)
	check_near(size.y, 1.0, 1e-5, "size returned")
	var b := WorldItem.bounds_of(mi)
	check_near(b.size.y, 1.0, 1e-5, "the long side is up")
	check_near(b.position.y, 0.0, 1e-5, "lower end at the origin")
	check_near(b.get_center().x, 0.0, 1e-5, "centred")
