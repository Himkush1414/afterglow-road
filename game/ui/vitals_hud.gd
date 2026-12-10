class_name VitalsHud
extends Control
## The vitals HUD (13 §10, 18 §4, Q-175), bottom left: a health bar
## (220 × 8 px at 1080 p) hidden at full health, and above it four 36 px
## rings for hunger, thirst, warmth and rest that show below ring_below,
## when changing fast, or always with the "always_vitals" setting, with an
## arrow when rising or falling; each need keeps its slot (Q-176). No
## numbers. Rates are measured over at least rate_window_gmin game minutes.
## Right of the rings, one slot per active status effect with a ring timer
## for the share of its defined duration left (Q-177: a plain disc until the
## icon set exists). Numbers: the "hud" tuning group.

const NEEDS: Array[String] = ["hunger", "thirst", "warmth", "rest"]
const REF_HEIGHT := 1080.0
const MARGIN_PX := 32.0
const BAR_SIZE := Vector2(220.0, 8.0)
const RING_PX := 36.0
const RING_WIDTH := 4.0
const RING_GAP_PX := 12.0
const ARROW_FONT := 14
const TRACK := Color(1.0, 1.0, 1.0, 0.18)
const FILL := Color(0.93, 0.93, 0.9, 0.9)
const LOW := Color(0.95, 0.68, 0.25, 0.95)
const CRITICAL := Color(0.9, 0.3, 0.25, 0.95)

## Shown state, read by tests: need -> {shown, arrow (-1/0/1), value}.
var rings := {}
var bar_shown := false
## Active effects, sorted: [{id, left (0..1)}].
var effects: Array[Dictionary] = []
var health_ratio := 1.0
var always := false
var top := 100.0

var _cfg := {}
var _samples := {}  # need -> [gmin, value] of the rate window start
var _rates := {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for need in NEEDS:
		rings[need] = {"shown": false, "arrow": 0, "value": 0.0}
		_rates[need] = 0.0


## Uses the "hud" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key: String in [
		"ring_below", "fast_pgh", "arrow_pgh", "rate_window_gmin", "low", "critical"
	]:
		if not cfg.has(key):
			return false
	_cfg = cfg
	return true


## Whether a ring with `value` changing at `rate_pgh` per game hour shows.
static func ring_shown(value: float, rate_pgh: float, cfg: Dictionary, show_all: bool) -> bool:
	return show_all or value < float(cfg.ring_below) or absf(rate_pgh) >= float(cfg.fast_pgh)


## −1 falling, 1 rising, 0 steady.
static func arrow_of(rate_pgh: float, cfg: Dictionary) -> int:
	if absf(rate_pgh) < float(cfg.arrow_pgh):
		return 0
	return 1 if rate_pgh > 0.0 else -1


## Reads `v` at game minute `now_gmin` and updates what is shown.
func show_vitals(v: Vitals, now_gmin: float) -> void:
	if _cfg.is_empty():
		return
	for need in NEEDS:
		var value := float(v.get(need))
		var start: Array = _samples.get(need, [])
		if start.is_empty() or now_gmin < float(start[0]):
			_samples[need] = [now_gmin, value]
		elif now_gmin - float(start[0]) >= float(_cfg.rate_window_gmin):
			_rates[need] = (value - float(start[1])) / (now_gmin - float(start[0])) * 60.0
			_samples[need] = [now_gmin, value]
		var rate: float = _rates[need]
		rings[need] = {
			"shown": ring_shown(value, rate, _cfg, always),
			"arrow": arrow_of(rate, _cfg),
			"value": value,
		}
	effects.clear()
	if v.effects != null:
		for id in v.effects.active(now_gmin):
			var lasts := v.effects.duration_gmin(id, v.gmin_real_s)
			var left := v.effects.left_gmin(id, now_gmin) / lasts if lasts > 0.0 else 1.0
			effects.append({"id": id, "left": clampf(left, 0.0, 1.0)})
	health_ratio = clampf(v.health / top, 0.0, 1.0)
	bar_shown = always or health_ratio < 1.0
	queue_redraw()


func _draw() -> void:
	var s := hud_scale()
	var bottom := size.y - MARGIN_PX * s
	var x := MARGIN_PX * s
	var bar := BAR_SIZE * s
	if bar_shown:
		var r := Rect2(Vector2(x, bottom - bar.y), bar)
		draw_rect(r, TRACK)
		draw_rect(Rect2(r.position, Vector2(bar.x * health_ratio, bar.y)), _colour(health_ratio))
	var ring := RING_PX * s
	var cy := bottom - bar.y - RING_GAP_PX * s - ring * 0.5
	var cx := x + ring * 0.5
	var rad := ring * 0.5 - RING_WIDTH * s * 0.5
	var a0 := -PI * 0.5
	for need in NEEDS:
		var st: Dictionary = rings[need]
		var c := Vector2(cx, cy)
		cx += ring + RING_GAP_PX * s  # fixed slots: a lone ring keeps its place (Q-176)
		if not st.shown:
			continue
		var ratio := clampf(float(st.value) / top, 0.0, 1.0)
		draw_arc(c, rad, 0.0, TAU, 48, TRACK, RING_WIDTH * s, true)
		if ratio > 0.0:
			draw_arc(c, rad, a0, a0 + TAU * ratio, 48, _colour(ratio), RING_WIDTH * s, true)
		if int(st.arrow) != 0:
			var tip := c + Vector2(0.0, -rad * 0.45 * float(st.arrow))
			var base := c + Vector2(0.0, rad * 0.35 * float(st.arrow))
			var w := rad * 0.35
			draw_colored_polygon(
				PackedVector2Array([tip, base + Vector2(-w, 0.0), base + Vector2(w, 0.0)]), FILL
			)
	for e in effects:
		var c := Vector2(cx, cy)
		cx += ring + RING_GAP_PX * s
		draw_circle(c, rad * 0.45, FILL)
		draw_arc(c, rad, 0.0, TAU, 48, TRACK, RING_WIDTH * s, true)
		draw_arc(c, rad, a0, a0 + TAU * float(e.left), 48, FILL, RING_WIDTH * s, true)


## Screen-height scale times the HUD scale setting.
func hud_scale() -> float:
	var h := size.y if size.y > 0.0 else REF_HEIGHT
	return h / REF_HEIGHT * float(Settings.get_value("gameplay", "hud_scale"))


func _colour(ratio: float) -> Color:
	var value := ratio * top
	if value < float(_cfg.get("critical", 0.0)):
		return CRITICAL
	if value < float(_cfg.get("low", 0.0)):
		return LOW
	return FILL
