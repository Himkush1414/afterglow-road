class_name TouchButtons
extends Control
## The round buttons of the touch controls (18 §3.4): where each one is, which
## intent it holds down, the word on it, and when it is there at all. Drawn
## here; TouchControls brings the fingers.

## Intent -> middle and size: x and y as shares of the safe area, the
## diameter as a share of the screen's height.
const LAYOUT := {
	&"primary": Vector3(0.88, 0.72, 0.15),
	&"jump": Vector3(0.95, 0.50, 0.11),
	&"crouch": Vector3(0.79, 0.89, 0.10),
	&"interact": Vector3(0.77, 0.60, 0.12),
	&"secondary": Vector3(0.68, 0.80, 0.10),
	&"drop": Vector3(0.96, 0.30, 0.08),
	&"rotate_cw": Vector3(0.58, 0.74, 0.09),
	&"inventory": Vector3(0.95, 0.08, 0.09),
	&"build": Vector3(0.86, 0.08, 0.09),
	&"journal": Vector3(0.77, 0.08, 0.09),
	&"pause": Vector3(0.04, 0.06, 0.07),
}
## The words of the buttons that are always there.
const WORDS := {
	&"primary": "label.use",
	&"jump": "label.jump",
	&"crouch": "label.crouch",
	&"inventory": "label.bag",
	&"build": "label.build",
	&"journal": "intent.journal",
	&"pause": "intent.pause",
}
## A finger may miss the drawn circle by this share of its radius.
const NEAR := 1.3
## The word fills this share of the button; it is at most this share high.
const WORD_WIDE := 0.84
const WORD_HIGH := 0.24
const BACK := Color(0.05, 0.05, 0.05, 0.38)
const BACK_HELD := Color(0.75, 0.75, 0.7, 0.45)
const RIM := Color(1.0, 1.0, 1.0, 0.4)
const TEXT := Color(1.0, 1.0, 1.0, 0.92)

## Whose hands the buttons serve, or null.
var player: Player
## The part of the screen they are placed in.
var safe := Rect2()
## Intent -> the word on each button that is there now.
var shown := {}
## The intents held down now.
var held: Array[StringName] = []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Looks again which buttons are there.
func refresh(area: Rect2) -> void:
	var now := {}
	for intent: StringName in WORDS:
		now[intent] = tr(WORDS[intent])
	if player != null:
		now.merge(_words_for(player), true)
	if now != shown or area != safe:
		shown = now
		safe = area
		queue_redraw()


## The words of the buttons that come and go with what `p` can do.
func _words_for(p: Player) -> Dictionary:
	var out := {}
	var it := p.interactor.focused if p.interactor != null else null
	if is_instance_valid(it):
		if it.primary_key != "":
			out[&"interact"] = tr(it.primary_key)
		if it.hold_key != "" and not out.has(it.hold_intent):
			out[it.hold_intent] = _to_hold(it.hold_key)
	else:
		var word := WaterRules.word(p.held_stack)
		if word != "" and p.motor != null and p.interactor != null:
			var eye := p.cam.global_transform
			if WaterRules.fresh_ahead(p.motor.water, eye, p.interactor.reach_m) != null:
				out[&"interact"] = tr(word) if p.held_stack == null else _to_hold(word)
	if p.placing():
		out[&"primary"] = tr("action.place")
		out[&"secondary"] = tr("common.cancel")
		out[&"rotate_cw"] = tr("label.turn")
	elif p.held_stack != null:
		out[&"drop"] = tr("action.drop")
		if not out.has(&"secondary"):
			out[&"secondary"] = tr("action.place")
	return out


## The word of an action that needs the button held down.
func _to_hold(key: String) -> String:
	return tr("prompt.hold").format({"action": tr(key)})


## The middle of `intent`'s button.
func middle(intent: StringName) -> Vector2:
	var at: Vector3 = LAYOUT[intent]
	return safe.position + safe.size * Vector2(at.x, at.y)


func radius(intent: StringName) -> float:
	return (LAYOUT[intent] as Vector3).z * get_viewport_rect().size.y * 0.5


## The button a finger at `at` means: the one it is relatively nearest to, or &"".
func button_at(at: Vector2) -> StringName:
	var best := &""
	var least := NEAR
	for intent: StringName in shown:
		var far := at.distance_to(middle(intent)) / radius(intent)
		if far <= least:
			best = intent
			least = far
	return best


## Holds `intent` down or lets it go; `long`: as if held for a while already.
func hold(intent: StringName, on: bool, long := false) -> void:
	if on and not intent in held:
		held.append(intent)
	elif not on:
		held.erase(intent)
	InputRouter.act(intent, on, long)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	for intent: StringName in shown:
		var at := middle(intent)
		var r := radius(intent)
		draw_circle(at, r, BACK_HELD if intent in held else BACK, true, -1.0, true)
		draw_arc(at, r, 0.0, TAU, 40, RIM, maxf(r * 0.03, 1.0), true)
		var word: String = shown[intent]
		var px := int(r * 2.0 * WORD_HIGH)
		var wide := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if wide > r * 2.0 * WORD_WIDE:
			px = maxi(int(px * r * 2.0 * WORD_WIDE / wide), 8)
			wide = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var base := (font.get_ascent(px) - font.get_descent(px)) * 0.5
		var from := at + Vector2(-wide * 0.5, base)
		draw_string(font, from, word, HORIZONTAL_ALIGNMENT_LEFT, -1, px, TEXT)
