extends TestCase
## The fire's look follows the fire (09 §8) with made-up items and numbers:
## heat level to every part, one level lower in rain, the flame growing
## while the tinder burns, pieces and the ember burst, scorch and ash,
## smoke with the lay wetness, steam with the rain load.

const FIRE := {
	"types": {"pit": {"capacity_gmin": 200.0, "classes": ["T", "K", "F"], "max_heat": 4}},
	"kindling_max": 2,
	"heat_by_fuel": [[10.0, 2], [50.0, 3]],
	"heat_above": 4,
	"kindling_heat": 2,
	"embers_heat": 1,
	"hot_fuel_heat": 2,
	"embers_gmin": 8.0,
	"relight_s": 2.0,
	"charcoal_per_gmin": 25.0,
	"charcoal_max": 3,
	"charcoal_item": "",
	"rate_wind": 0.1,
	"rate_rain": 1.0,
	"rain_out_per_heat": 0.25,
	"rain_out_gmin": 5.0,
	"wet_gain_gmin": 10.0,
	"dry_gmin": 60.0,
	"douse_liters": 1.0,
	"smother_max_heat": 2,
	"warmth_c": [0.0, 2.0, 6.0, 12.0],
	"warmth_radius_m": [0.0, 1.0, 2.0, 4.0],
	"warmth_enclosure": 0.5,
	"warmth_enclosed_radius": 2.0,
	"dries_gmin": [0.0, 0.0, 30.0, 10.0],
	"burn_core_m": 0.5,
	"burn_min_heat": 2,
	"burn_hp_s": 3.0,
	"cook_station": "pit",
	"char_gmin": 30.0,
	"pot_item": "pot",
	"boil_recipe": "",
	"cook_min_heat": 2,
}
const FX := {
	"flame_m": [0.0, 0.0, 0.4, 0.8, 1.2],
	"cards": 3,
	"cards_phone": 2,
	"width_ratio": 0.6,
	"intensity": 4.0,
	"lean_ms": 4.0,
	"lean_max_deg": 50.0,
	"light_colour": "#FF8040",
	"light_range_m": [0.0, 2.0, 4.0, 8.0, 12.0],
	"light_energy": [0.0, 0.5, 1.0, 2.0, 4.0],
	"flicker_fast": 0.1,
	"flicker_fast_hz": 8.0,
	"flicker_slow": 0.1,
	"flicker_slow_hz": 1.0,
	"light_lift": 0.5,
	"light_lift_min_m": 0.2,
	"embers_by_level": [0, 0, 20, 40, 60],
	"embers_phone": 0.5,
	"ember_life_s": 1.0,
	"ember_rise_ms": 1.0,
	"ember_size_m": 0.03,
	"ember_radius_m": 0.1,
	"ember_wind": 0.4,
	"ember_burst": 10,
	"smoke_by_level": [0, 8, 16, 24, 32],
	"smoke_phone": 0.5,
	"smoke_wet": 0.5,
	"smoke_life_s": 2.0,
	"smoke_rise_ms": 1.0,
	"smoke_size_m": 0.5,
	"smoke_wind": 0.3,
	"smoke_colour": "#80808066",
	"glow_m": [0.0, 0.5, 0.8, 1.2, 1.6],
	"glow_energy": [0.0, 0.3, 0.6, 1.0, 1.5],
	"glow_colour": "#FF8040",
	"scorch_m": 0.7,
	"ash_m": 0.4,
	"haze_base": 0.7,
	"haze_scale": 1.2,
	"haze_width": 0.6,
	"haze_strength": 0.01,
	"steam_max": 10,
	"steam_life_s": 1.0,
	"steam_rise_ms": 1.0,
	"steam_size_m": 0.3,
	"steam_colour": "#F0F0F080",
	"pieces_max": 6,
	"piece_ring_m": 0.2,
	"piece_tilt_deg": 30.0,
	"collapse_at": 0.7,
	"collapse_drop_m": 0.04,
	"char_colour": "#FF6020",
	"char_glow": 2.0,
}

var _nodes: Array[Node] = []
var _items := {}


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _item_of(id: StringName) -> ItemDef:
	return _items.get(String(id))


func _fire_and_look(fuel_pieces: int) -> Array:
	var f := FireSource.new()
	_nodes.append(f)
	check(f.setup(FIRE, "pit"), ", ".join(f.errors))
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	for i in fuel_pieces:
		f.add(_item("wood", 20.0, "F"))
	var v := FireVisual.new()
	_nodes.append(v)
	check(v.setup(FX, false, _item_of), "setup")
	v.bind(f)
	return [f, v]


func test_level_rain_and_ignition() -> void:
	var fv := _fire_and_look(2)
	var f: FireSource = fv[0]
	var v: FireVisual = fv[1]
	check(not v.flame.visible, "laid: no flame")
	check(not v.ground.scorch.visible, "laid: no scorch")
	check_eq(v.pieces.slots.size(), 5, "tinder, two sticks, two logs")
	f.ignite(0.0)
	f.advance_to(0.5)
	v.refresh()
	check_near(v.flame.height_m, 0.4 * 0.25, 1e-6, "a quarter of the tinder: a quarter flame")
	f.advance_to(1.5)
	v.refresh()
	check_near(v.flame.height_m, 0.4 * 0.75, 1e-6, "the flame grows with the tinder")
	check(v.ground.scorch.visible, "lit: scorched")
	f.advance_to(3.0)
	v.refresh()
	check_eq(f.heat_level(), 3, "burning at level 3")
	check_near(v.flame.height_m, 0.8, 1e-6, "level-3 flame")
	check_eq(v.light.level, 3, "level-3 light")
	check_eq(v.embers.level, 3, "level-3 embers")
	v.set_weather(Vector3.RIGHT, 4.0, 0.3)
	v.refresh()
	check_near(v.flame.height_m, 0.4, 1e-6, "rain: the flame one level lower")
	check_eq(v.light.level, 2, "rain: the light one level lower")
	check_eq(v.embers.level, 3, "the embers keep the real level")
	check_eq(v.steam.count, 3, "steam from the rain load")
	check(v.flame.lean_rad > 0.0, "the wind reaches the flame")
	v.set_weather(Vector3.RIGHT, 0.0, 0.0)
	v.refresh()
	check_near(v.flame.height_m, 0.8, 1e-6, "dry again: level 3")
	check_eq(v.steam.count, 0, "no steam when dry")


func test_pieces_burst_ash_and_smoke() -> void:
	var fv := _fire_and_look(1)
	var f: FireSource = fv[0]
	var v: FireVisual = fv[1]
	f.ignite(0.0)
	f.advance_to(4.0)
	v.refresh()
	check(not v.embers.burst_fx.emitting, "no burst yet")
	f.add(_item("wood", 20.0, "F"))
	v.refresh()
	check(v.embers.burst_fx.emitting, "fuel added: a burst")
	check_near(v.pieces.burned[0], 0.4, 1e-6, "the first stick 40 % burned")
	check(not v.ground.ash.visible, "no ash while burning")
	f.advance_to(200.0)
	v.refresh()
	check_eq(f.state, FireSource.State.OUT, "burned out")
	check(v.ground.ash.visible, "ash after the burn")
	check(v.ground.scorch.visible, "scorch stays")
	check(not v.flame.visible, "no flame when out")
	var g := _fire_and_look(0)
	var wet: FireSource = g[0]
	var look: FireVisual = g[1]
	wet.ignite(0.0)
	wet.advance_to(2.0)
	look.refresh()
	var dry_count := look.smoke.count
	wet.wetness = 1.0
	look.refresh()
	check(look.smoke.count > dry_count, "a damp lay smokes more")


func test_shadows_on_desktop_and_phone() -> void:
	var holder := Node3D.new()
	_nodes.append(holder)
	tree.root.add_child(holder)
	var looks: Array = []
	for x: float in [5.0, 1.0, 3.0]:
		var v := FireVisual.new()
		check(v.setup(FX, false, _item_of), "setup")
		v.position.x = x
		holder.add_child(v)
		v.set_process(false)
		v.light.show_level(3)
		looks.append(v)
	looks[2].light.show_level(0)
	FireVisual.pick_shadows(looks, Vector3.ZERO, false)
	check(
		looks[0].light.shadow_enabled and looks[1].light.shadow_enabled, "desktop: both lit fires"
	)
	check(not looks[2].light.shadow_enabled, "an unlit fire casts none")
	looks[2].light.show_level(3)
	for v: FireVisual in looks:
		FireVisual.pick_shadows(looks, v.global_position, false)
		var on := looks.filter(func(o: FireVisual) -> bool: return o.light.shadow_enabled)
		check_eq(on.size(), FireVisual.DESKTOP_SHADOWS, "desktop: no more than these")
		check(v in on, "and the nearest is one of them")
	looks[2].light.show_level(0)
	FireVisual.pick_shadows(looks, Vector3.ZERO, true)
	check(looks[1].light.shadow_enabled, "phone: the nearest lit fire")
	check(not looks[0].light.shadow_enabled, "phone: the farther one casts none")
	check(not looks[2].light.shadow_enabled, "phone: unlit, none")


func test_own_meshes_on_the_fire_layer() -> void:
	var fv := _fire_and_look(1)
	var v: FireVisual = fv[1]
	var fx := FireGround.fx_layer_mask()
	var piece := FireGround.piece_layer_mask()
	var seen := 0
	for n in v.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi == v.ground.ash:
			check(gi.layers & (fx | piece) == 0, "the ash bed stays on the ground layers")
		elif v.pieces.is_ancestor_of(gi):
			check_eq(gi.layers, piece, "%s on the piece layer" % gi.name)
			seen += 1
		else:
			check_eq(gi.layers, fx, "%s on the fire layer" % gi.name)
			seen += 1
	check(seen >= 8, "flame cards, particles, haze and pieces: %d" % seen)
	check(v.light.light_cull_mask & piece == 0, "the fire light skips the pieces")
	check(v.light.light_cull_mask & fx == 0, "and its own smoke and steam")
	check(v.light.light_cull_mask & 1 != 0, "but lights the ground")
