extends TestCase
## Burnable things (09 §6) with made-up numbers: who can burn, the ignite
## time with rain, burning time and level by mass, charcoal, and the
## distance to the nearest point of the box.

const CFG := {
	"burn_rain_mult": 2.0,
	"burn_heavy_kg": 20.0,
	"burn_levels": [2, 3],
	"burn_char_chance": 0.5,
	"burn_char_min_kg": 1.0,
	"burn_char_materials": ["timber"],
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _mat(id: String, flammable: bool, ignite_s: float, gmin_per_kg: float) -> MaterialDef:
	var m := MaterialDef.new()
	m.id = StringName(id)
	m.flammable = flammable
	m.ignite_s = ignite_s
	m.burn_gmin_per_kg = gmin_per_kg
	return m


func _burnable(m: MaterialDef, mass: float, uid := 1) -> Burnable:
	var b := Burnable.new()
	b.uid = uid
	_nodes.append(b)
	check(b.setup(m, mass, CFG), ", ".join(b.errors))
	return b


func test_setup_needs_its_keys_and_a_material() -> void:
	var b := Burnable.new()
	_nodes.append(b)
	check(not b.setup(_mat("timber", true, 8.0, 30.0), 1.0, {}), "no tuning: refused")
	check_eq(b.errors.size(), CFG.size(), "every key named")
	check(not b.setup(null, 1.0, CFG), "no material: refused")


func test_only_flammable_materials_burn() -> void:
	var wall := _burnable(_mat("cement", false, 0.0, 0.0), 50.0)
	check(not wall.can_burn(), "not flammable")
	check_eq(wall.ignite_after_s(0.0), INF, "never ready")
	check(not wall.expose(1000.0, 0.0), "no exposure makes it ready")
	check(not wall.ignite(0.0), "cannot be lit")
	var odd := _burnable(_mat("odd", true, 0.0, 1.0), 1.0)
	check(not odd.can_burn(), "flammable without an ignite time: never")


func test_exposure_until_ready_and_rain() -> void:
	var plank := _burnable(_mat("timber", true, 8.0, 30.0), 3.0)
	check_eq(plank.ignite_after_s(0.0), 8.0, "dry: the material's time")
	check_near(plank.ignite_after_s(0.5), 16.0, 1e-6, "rain load 0.5: twice as long")
	check(not plank.expose(7.9, 0.0), "not yet at 7.9 s")
	check(plank.expose(0.1, 0.0), "ready at 8 s")
	check_eq(plank.state, Burnable.State.IDLE, "ready does not light it")
	var wet := _burnable(_mat("timber", true, 8.0, 30.0), 3.0)
	check(not wet.expose(8.0, 0.5), "in rain 8 s is not enough")
	check(wet.expose(8.0, 0.5), "16 s is")


func test_burns_by_mass_then_is_gone() -> void:
	var plank := _burnable(_mat("timber", true, 8.0, 30.0), 3.0)
	check_eq(plank.heat_level(), 0, "no heat before it burns")
	check(plank.ignite(10.0), "lit")
	check(not plank.ignite(10.0), "once")
	check_eq(plank.heat_level(), 2, "light: the first level")
	check_near(plank.ends_gmin, 10.0 + 3.0 * 30.0, 1e-6, "mass × minutes per kg")
	check(not plank.expose(100.0, 0.0), "no exposure while burning")
	var gone := []
	plank.burnt.connect(func(c: int) -> void: gone.append(c))
	plank.advance_to(99.9)
	check(gone.is_empty() and plank.state == Burnable.State.BURNING, "still burning")
	plank.advance_to(100.0)
	check_eq(gone.size(), 1, "gone at its end")
	check_eq(plank.state, Burnable.State.BURNT)
	plank.advance_to(200.0)
	check_eq(gone.size(), 1, "reported once")
	var beam := _burnable(_mat("timber", true, 8.0, 30.0), 20.0)
	beam.ignite(0.0)
	check_eq(beam.heat_level(), 3, "at the heavy mass: the second level")


func test_resume_burns_on_to_a_saved_end() -> void:
	var plank := _burnable(_mat("timber", true, 8.0, 30.0), 3.0)
	check(plank.resume(55.0), "resumed")
	check(plank.state == Burnable.State.BURNING and plank.ends_gmin == 55.0, "to the saved end")
	check(not plank.resume(70.0), "once")
	var gone := []
	plank.burnt.connect(func(c: int) -> void: gone.append(c))
	plank.advance_to(60.0)
	check_eq(gone.size(), 1, "an end passed while away: gone at the next step")
	var wall := _burnable(_mat("cement", false, 0.0, 0.0), 50.0)
	check(not wall.resume(55.0) and wall.state == Burnable.State.IDLE, "never for a wall")


func test_charcoal_by_material_mass_and_chance() -> void:
	var cloth := _burnable(_mat("cloth", true, 4.0, 12.0), 5.0)
	check_eq(cloth.charcoal(), 0, "not a listed material")
	var twig := _burnable(_mat("timber", true, 8.0, 30.0), 1.0)
	check_eq(twig.charcoal(), 0, "not over the minimum mass")
	var left := 0
	for uid in range(1, 201):
		left += _burnable(_mat("timber", true, 8.0, 30.0), 3.0, uid).charcoal()
	check(left > 70 and left < 130, "about half of 200 leave charcoal: %d" % left)
	var again := _burnable(_mat("timber", true, 8.0, 30.0), 3.0, 7)
	check_eq(again.charcoal(), _burnable(_mat("timber", true, 8.0, 30.0), 3.0, 7).charcoal())


func test_distance_to_the_nearest_point_of_the_box() -> void:
	var root := Node3D.new()
	_nodes.append(root)
	tree.root.add_child(root)
	var plank := Burnable.new()
	plank.size = Vector3(2.0, 0.1, 0.3)
	root.add_child(plank)
	plank.position = Vector3(1.5, 0.0, 0.0)
	check_near(plank.distance_to(Vector3.ZERO), 0.5, 1e-6, "from its near end, not its centre")
	check_near(plank.distance_to(Vector3(1.5, 0.0, 0.0)), 0.0, 1e-6, "inside: 0")
	plank.rotation.y = PI * 0.5
	check_near(plank.distance_to(Vector3.ZERO), 1.35, 1e-5, "turned: its side faces the point")
