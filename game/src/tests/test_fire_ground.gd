extends TestCase
## Fire ground (09 §8) with made-up numbers: glow size and energy per heat
## level, hidden at 0, a scorch mark that stays, the ash bed switch, shared
## textures.

const CFG := {
	"glow_m": [0.0, 0.5, 1.0, 1.5],
	"glow_energy": [0.0, 0.4, 1.0, 0.0],
	"glow_colour": "#FF9040",
	"scorch_m": 0.7,
	"ash_m": 0.4,
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _ground() -> FireGround:
	var g := FireGround.new()
	_nodes.append(g)
	check(g.setup(CFG), "setup")
	return g


func test_glow_follows_the_level() -> void:
	var g := _ground()
	check(not g.glow.visible, "level 0: no glow")
	g.show_level(2)
	check(g.glow.visible, "level 2 glows")
	check(g.glow.size.is_equal_approx(Vector3(2.0, 2.0, 2.0)), "radius 1: %s" % g.glow.size)
	check_near(g.glow.emission_energy, 1.0, 1e-6, "energy")
	var tex := g.glow.texture_emission as GradientTexture2D
	check(tex.gradient.get_color(0).is_equal_approx(Color("#FF9040")), "warm colour baked in")
	g.show_level(3)
	check(not g.glow.visible, "energy 0: hidden")
	g.show_level(9)
	check_near(g.glow.size.x, 3.0, 1e-6, "above the table: the last radius")
	check(not FireGround.new().setup({}), "missing keys refused")


func test_scorch_stays_and_ash_switches() -> void:
	var g := _ground()
	check(not g.scorch.visible, "no scorch before burning")
	g.mark_scorched()
	g.show_level(0)
	check(g.scorch.visible, "the scorch mark stays")
	check_near(g.scorch.size.x, 1.4, 1e-6, "scorch radius")
	check(not g.ash.visible, "no ash at first")
	g.show_ash(true)
	check(g.ash.visible, "ash bed shown")
	check_near(g.ash.scale.x, 0.4, 1e-6, "ash radius")
	g.show_ash(false)
	check(not g.ash.visible, "ash bed hidden")
	var other := _ground()
	check(g.glow.texture_emission == other.glow.texture_emission, "one glow texture for all")
	check(g.scorch.texture_albedo == other.scorch.texture_albedo, "one mark texture for all")


func test_a_scorch_decal_of_any_radius() -> void:
	var d := FireGround.scorch_decal(0.25)
	_nodes.append(d)
	check(d.size.is_equal_approx(Vector3(0.5, 2.0 * FireGround.DEPTH_M, 0.5)), "its radius")
	check(d.texture_albedo == _ground().scorch.texture_albedo, "the fire's mark texture")
	check(d.modulate.is_equal_approx(FireGround.SCORCH_COLOUR), "the scorch colour")
	check(d.cull_mask & FireGround.fx_layer_mask() == 0, "skips the fire layer")
	check(d.cull_mask & FireGround.piece_layer_mask() == 0, "skips the pieces")
	check(d.cull_mask & 1 != 0, "marks the default layer")


func test_each_colour_keeps_its_glow() -> void:
	var blue := CFG.duplicate()
	blue.glow_colour = "#4060FF"
	var b := FireGround.new()
	_nodes.append(b)
	check(b.setup(blue), "setup")
	var w := _ground()
	var tb := b.glow.texture_emission as GradientTexture2D
	var tw := w.glow.texture_emission as GradientTexture2D
	check(tb.gradient.get_color(0).is_equal_approx(Color("#4060FF")), "first colour kept")
	check(tw.gradient.get_color(0).is_equal_approx(Color("#FF9040")), "second colour its own")
	check(tw == _ground().glow.texture_emission, "same colour: shared texture")


func test_decals_skip_the_fire_layer() -> void:
	var g := _ground()
	var fx := FireGround.fx_layer_mask()
	for d: Decal in [g.glow, g.scorch]:
		check(d.cull_mask & fx == 0, "%s skips the fire layer" % d.name)
		check(d.cull_mask & FireGround.piece_layer_mask() == 0, "%s skips the pieces" % d.name)
		check(d.cull_mask & 1 != 0, "%s marks the default layer" % d.name)
	check(g.ash.layers & 1 != 0, "the ash bed takes the marks")
	var holder := Node3D.new()
	_nodes.append(holder)
	var m := MeshInstance3D.new()
	holder.add_child(m)
	FireGround.to_fx_layer(holder)
	check_eq(m.layers, fx, "a child mesh moved to the fire layer")
	FireGround.to_fx_layer(holder, FireGround.piece_layer_mask())
	check_eq(m.layers, FireGround.piece_layer_mask(), "or to the given layer")
