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
