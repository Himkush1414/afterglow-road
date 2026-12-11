extends TestCase
## Heat haze (09 §8) with made-up numbers: size and place from the flame
## height of the level, hidden without a flame, none on the phone path,
## drawn before the flame, one shared mesh.

const CFG := {
	"flame_m": [0.0, 0.0, 0.5, 1.0],
	"haze_base": 0.8,
	"haze_scale": 1.5,
	"haze_width": 0.6,
	"haze_strength": 0.02,
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _haze(phone := false) -> FireHaze:
	var h := FireHaze.new()
	_nodes.append(h)
	check(h.setup(CFG, phone), "setup")
	return h


func test_size_follows_the_flame() -> void:
	var h := _haze()
	check(not h.visible, "no flame: no haze")
	h.show_level(3)
	check(h.visible, "shows above a flame")
	check_near(h.height_m, 1.5, 1e-6, "1.5 x the flame height")
	check_near(h.position.y, 0.8, 1e-6, "starts at 0.8 of the flame")
	check_near(float(h.get_instance_shader_parameter("haze_width")), 0.6, 1e-6, "width")
	h.show_level(1)
	check(not h.visible, "flame height 0: hidden")
	check(h.custom_aabb.end.y >= 1.5 - 1e-6, "bounds hold the tallest haze")
	check(h.custom_aabb.size.x >= 1.2 - 1e-6, "and its width")
	check(not FireHaze.new().setup({}, false), "missing keys refused")


func test_phone_path_and_draw_order() -> void:
	var p := _haze(true)
	p.show_level(3)
	check(not p.enabled and not p.visible, "no haze on the phone path")
	check(p.mesh == null, "nothing built on the phone path")
	var h := _haze()
	var mat := (h.mesh as QuadMesh).material as ShaderMaterial
	check(mat.render_priority < 0, "drawn before the flame")
	check(h.mesh == _haze().mesh, "one mesh for every fire")
