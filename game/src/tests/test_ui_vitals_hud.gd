extends TestCase
## The vitals HUD (13 §10, 18 §4, Q-175): ring and bar visibility, arrows,
## rates over game minutes; rules derived from the "hud" tuning group.

var _cfg: Dictionary
var _hud: VitalsHud
var _v: Vitals


func before_each() -> void:
	_cfg = ContentDB.tuning("hud")
	_hud = VitalsHud.new()
	check(_hud.setup(_cfg), "hud tuning")
	tree.root.add_child(_hud)
	_v = Vitals.new()
	_v.setup(ContentDB.tuning("vitals"))
	for need in Vitals.NEEDS:
		_v.set(need, 100.0)
	_v.health = 100.0


func after_each() -> void:
	_hud.free()


func test_rules() -> void:
	var below := float(_cfg.ring_below)
	var fast := float(_cfg.fast_pgh)
	check(not VitalsHud.ring_shown(below, 0.0, _cfg, false), "at the threshold: hidden")
	check(VitalsHud.ring_shown(below - 1.0, 0.0, _cfg, false), "below: shown")
	check(VitalsHud.ring_shown(100.0, -fast, _cfg, false), "falling fast: shown")
	check(VitalsHud.ring_shown(100.0, 0.0, _cfg, true), "always")
	var arrow := float(_cfg.arrow_pgh)
	check_eq(VitalsHud.arrow_of(arrow * 0.5, _cfg), 0, "steady")
	check_eq(VitalsHud.arrow_of(arrow, _cfg), 1, "rising")
	check_eq(VitalsHud.arrow_of(-arrow, _cfg), -1, "falling")


func test_shown_state_follows_the_vitals() -> void:
	_hud.show_vitals(_v, 0.0)
	check(not _hud.bar_shown, "full health: no bar")
	check(not _hud.rings.hunger.shown, "full: no ring")
	_v.health = 50.0
	_v.thirst = float(_cfg.ring_below) - 1.0
	var window := float(_cfg.rate_window_gmin)
	_v.warmth = 100.0 - float(_cfg.fast_pgh) * window / 60.0 * 2.0  # twice the fast rate
	_hud.show_vitals(_v, window)
	check(_hud.bar_shown and absf(_hud.health_ratio - 0.5) < 1e-6, "bar at half")
	check(_hud.rings.thirst.shown, "low thirst shows")
	check(_hud.rings.warmth.shown, "warmth falling fast shows")
	check_eq(_hud.rings.warmth.arrow, -1, "falling arrow")
	check_eq(_hud.rings.hunger.arrow, 0, "steady hunger")
	_hud.always = true
	_hud.show_vitals(_v, window + 1.0)
	check(_hud.rings.hunger.shown and _hud.rings.rest.shown, "always shows all")


func test_effects_show_with_the_share_left() -> void:
	var fx := StatusEffects.new()
	check(fx.setup(ContentDB.tuning("effects")), "effects tuning")
	_v.effects = fx
	var ids: Array = (ContentDB.tuning("effects").defs as Dictionary).keys()
	ids.sort()
	var id: String = ids[0]
	var lasts := fx.duration_gmin(id, _v.gmin_real_s)
	fx.start(id, 0.0, _v.gmin_real_s)
	_hud.show_vitals(_v, lasts * 0.25)
	check_eq(_hud.effects.size(), 1, "one effect slot")
	check_eq(_hud.effects[0].id, id)
	check_near(float(_hud.effects[0].left), 0.75, 1e-6, "three quarters left")
	_hud.show_vitals(_v, lasts + 1.0)
	check_eq(_hud.effects.size(), 0, "ended: no slot")


func test_conditions_show_while_they_apply() -> void:
	_v.wetness = 0.0
	_hud.show_vitals(_v, 0.0)
	check_eq(_hud.conditions, [] as Array[String], "dry, no climate: none")
	var th := Thermal.new()
	var tcfg := ContentDB.tuning("thermal")
	check(th.setup(tcfg), "thermal tuning")
	var c := Thermal.Conditions.new()
	c.shelter = str((tcfg.shelter_c as Dictionary).keys()[0])
	c.enclosure = float(tcfg.shelter_enclosure)
	c.wind_eff_ms = float(_cfg.windy_ms)
	c.fire_c = 1.0
	_v.thermal = th
	_v.climate = c
	_v.wetness = 0.1
	_hud.show_vitals(_v, 1.0)
	check_eq(_hud.conditions, VitalsHud.CONDITIONS, "all four, in order")
	c.enclosure = float(tcfg.shelter_enclosure) * 0.5
	c.wind_eff_ms = float(_cfg.windy_ms) * 0.5
	c.fire_c = 0.0
	_hud.show_vitals(_v, 2.0)
	check_eq(_hud.conditions, ["wet"] as Array[String], "open, calm, no fire: wet only")


func test_minimal_fades_until_something_changes() -> void:
	var quiet := float(_cfg.minimal_idle_s) + float(_cfg.minimal_fade_s) + 0.1
	_hud.minimal = true
	_hud.show_vitals(_v, 0.0, 0.0)
	_hud.show_vitals(_v, 1.0, quiet)
	check_eq(_hud.modulate.a, 0.0, "unchanged: faded out")
	_v.thirst = float(_cfg.ring_below) - 1.0
	_hud.show_vitals(_v, 2.0, 0.1)
	check_eq(_hud.modulate.a, 1.0, "a ring appears: shown again")
	_hud.minimal = false
	_hud.show_vitals(_v, 3.0, quiet)
	check_eq(_hud.modulate.a, 1.0, "setting off: stays")


func test_fire_indicator_shows_the_fuel_share() -> void:
	_hud.show_vitals(_v, 0.0)
	check_eq(_hud.fire_fuel, -1.0, "no fire: hidden")
	_hud.show_fire(0.4)
	check_near(_hud.fire_fuel, 0.4, 1e-6, "the share given")
	_hud.show_fire(1.5)
	check_eq(_hud.fire_fuel, 1.0, "clamped to full")
	_hud.show_fire(0.0)
	check_eq(_hud.fire_fuel, 0.0, "an empty fire still shows")
	_hud.show_fire(-1.0)
	check_eq(_hud.fire_fuel, -1.0, "hidden again")


func test_fire_indicator_wakes_the_minimal_hud() -> void:
	var quiet := float(_cfg.minimal_idle_s) + float(_cfg.minimal_fade_s) + 0.1
	_hud.minimal = true
	_hud.show_vitals(_v, 0.0, 0.0)
	_hud.show_vitals(_v, 1.0, quiet)
	check_eq(_hud.modulate.a, 0.0, "unchanged: faded out")
	_hud.show_fire(0.5)
	_hud.show_vitals(_v, 2.0, 0.1)
	check_eq(_hud.modulate.a, 1.0, "the indicator appears: shown again")
	_hud.show_vitals(_v, 3.0, quiet)
	_hud.show_fire(0.4)
	_hud.show_vitals(_v, 4.0, 0.1)
	check_eq(_hud.modulate.a, 0.0, "only the fuel going down: stays faded")
	_hud.show_fire(-1.0)
	_hud.show_vitals(_v, 5.0, 0.1)
	check_eq(_hud.modulate.a, 1.0, "it goes: shown again")
