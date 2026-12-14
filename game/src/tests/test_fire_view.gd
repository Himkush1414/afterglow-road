extends TestCase
## Fire panel words (09 §7) with made-up numbers: state word per state and
## level, wet, chance words at their edges, fuel share, warnings.

const SRC := preload("res://src/tests/test_fire_source.gd")
const VIEW := {
	"burning_words": ["small", "small", "small", "steady", "roaring"],
	"chance_likely_pct": 70.0,
	"chance_uncertain_pct": 30.0,
	"smother_hold_s": 4.0,
}
const IGN := {"wind_free_ms": 2.0, "rain_above": 0.4}

var _items := {}
var _fires: Array[FireSource] = []


func after_each() -> void:
	for f in _fires:
		f.free()
	_fires.clear()


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _fire() -> FireSource:
	var f := FireSource.new()
	_fires.append(f)
	check(f.setup(SRC.CFG, "pit"), ", ".join(f.errors))
	return f


func _view() -> FireView:
	var v := FireView.new()
	check(v.setup(VIEW, IGN), ", ".join(v.errors))
	return v


func test_setup_needs_its_keys() -> void:
	var v := FireView.new()
	check(not v.setup({}, {}), "refused")
	check_eq(v.errors.size(), 6, "every key reported")


func test_state_words() -> void:
	var v := _view()
	var f := _fire()
	check_eq(v.state_key(f), "fire.state.empty", "empty")
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	check_eq(v.state_key(f), "fire.state.laid", "laid")
	f.wetness = 0.5
	check_eq(v.state_key(f), "fire.state.laid", "a damp lay is still laid")
	f.wetness = 1.0
	check_eq(v.state_key(f), "fire.state.wet", "a soaked lay reads wet")
	f.wetness = 0.0
	f.add(_item("wood", 20.0, "F"))
	f.add(_item("wood", 20.0, "F"))
	f.ignite(0.0)
	check_eq(v.state_key(f), "fire.state.igniting", "lighting")
	f.advance_to(2.0)
	check_eq([f.heat_level(), v.state_key(f)], [3, "fire.state.steady"], "level 3: steady")
	f.advance_to(40.0)
	check_eq([f.heat_level(), v.state_key(f)], [2, "fire.state.small"], "level 2: small")
	f.advance_to(48.0)
	check_eq(v.state_key(f), "fire.state.embers", "embers")
	f.advance_to(100.0)
	check_eq(v.state_key(f), "fire.state.out", "out")


func test_chance_words_at_their_edges() -> void:
	var v := _view()
	check_eq(v.chance_key(70.0), "fire.chance.likely", "70: likely")
	check_eq(v.chance_key(69.9), "fire.chance.uncertain", "under 70: uncertain")
	check_eq(v.chance_key(30.0), "fire.chance.uncertain", "30: uncertain")
	check_eq(v.chance_key(29.9), "fire.chance.unlikely", "under 30: unlikely")


func test_fuel_share() -> void:
	var f := _fire()
	check_eq(FireView.fuel_share(f), 0.0, "no fuel")
	f.add(_item("wood", 20.0, "F"))
	f.add(_item("wood", 20.0, "F"))
	check_near(FireView.fuel_share(f), 0.4, 1e-6, "40 of 100 minutes")


func test_warnings() -> void:
	var v := _view()
	var f := _fire()
	check_eq(v.warning_keys(f, 2.0, 0.4), PackedStringArray(), "calm and dry: none")
	check_eq(
		v.warning_keys(f, 2.5, 0.5),
		PackedStringArray(["fire.warn.wind", "fire.warn.rain"]),
		"wind and rain above their thresholds"
	)
	f.wetness = 0.2
	check_eq(v.warning_keys(f, 0.0, 0.0), PackedStringArray(["fire.warn.wet"]), "a damp lay")
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.ignite(0.0)
	check_eq(v.warning_keys(f, 0.0, 0.0), PackedStringArray(), "a flame dries the lay")


func test_nearest_fire_within_reach() -> void:
	var fires: Array = []
	for x: float in [6.0, 3.0, 30.0]:
		var f := _fire()
		f.position = Vector3(x, 0.0, 0.0)
		tree.root.add_child(f)
		fires.append(f)
	check(FireView.nearest(fires, Vector3.ZERO, 20.0) == fires[1], "the nearest of two in reach")
	check(FireView.nearest(fires, Vector3(29.0, 0.0, 0.0), 20.0) == fires[2], "from elsewhere")
	check(FireView.nearest(fires, Vector3(0.0, 4.0, 0.0), 5.0) == fires[1], "at exactly the reach")
	check(FireView.nearest(fires, Vector3(0.0, 0.0, -10.0), 5.0) == null, "none in reach")
	check(FireView.nearest([], Vector3.ZERO, 20.0) == null, "no fires")
