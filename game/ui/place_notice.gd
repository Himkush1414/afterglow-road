class_name PlaceNotice
extends Control
## Tells the player with a quiet title card that a special place begins: the
## name in wide letters, a line of text below, fine lines that grow out from
## a small blossom, and a few petals that drift away. Places come from the
## content file places.json; texts are translation keys. A place speaks when
## the player comes into its circle, and again only after a long absence.

const FILE := "places.json"
const RISE_S := 1.6
const HOLD_S := 4.6
const FALL_S := 2.2
## A place counts as left beyond this share of its radius.
const LEAVE := 1.2
## Seconds away from a place after which it is named again.
const AGAIN_S := 600.0
const LOOK_S := 0.5
const PETALS := 16
const LINE_PX := 260.0
const TITLE_PX := 44
const TEXT_PX := 19

var _places: Array[Place] = []
var _where := Callable()
var _wait := 0.0
var _t := INF  # seconds since the card began
var _tint := Color.WHITE
var _title: Label
var _line: Label


class Place:
	var id := ""
	var at := Vector2.ZERO  # engine x and z
	var radius := 0.0
	var title := ""
	var line := ""
	var tint := Color.WHITE
	var inside := false
	var away_s := INF


## Adds the notice for the places of the content to `ui`; none without their
## file. `where` returns the player's engine position.
static func add_to(ui: Node, world: WorldData, where: Callable) -> void:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return
	var old := ui.get_node_or_null(^"PlaceNotice")
	if old != null:  # of the player before
		ui.remove_child(old)
		old.queue_free()
	var out := PlaceNotice.new()
	out.name = "PlaceNotice"
	ui.add_child(out)
	ui.move_child(out, 0)
	out.setup(world, (doc as Dictionary).places, where)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_title = _label(TITLE_PX, 7)
	_line = _label(TEXT_PX, 2)
	visible = false


func setup(world: WorldData, places: Array, where: Callable) -> void:
	_where = where
	_places.clear()
	for p: Dictionary in places:
		var place := Place.new()
		place.id = String(p.id)
		var at := world.map_to_world(Vector3(float(p.map[0]), 0.0, float(p.map[1])))
		place.at = Vector2(at.x, at.z)
		place.radius = float(p.r_m)
		place.title = String(p.title)
		place.line = String(p.get("line", ""))
		place.tint = Color.html(String(p.get("tint", "#ffffff")))
		_places.append(place)


func _process(delta: float) -> void:
	_wait += delta
	if _wait >= LOOK_S and _where.is_valid():
		look(_where.call(), _wait)
		_wait = 0.0
	if visible:
		advance(delta)


## Looks which places the player at `pos` is in, `gone_s` after the last look.
func look(pos: Vector3, gone_s: float) -> void:
	for p in _places:
		var d := Vector2(pos.x, pos.z).distance_to(p.at)
		if p.inside:
			p.inside = d <= p.radius * LEAVE
			p.away_s = 0.0
			continue
		p.away_s += gone_s
		if d <= p.radius:
			p.inside = true
			if p.away_s >= AGAIN_S:
				show_place(p)


func show_place(p: Place) -> void:
	_title.text = tr(p.title)
	_line.text = tr(p.line) if p.line != "" else ""
	_tint = p.tint
	_t = 0.0
	visible = true
	advance(0.0)


## Text of the title shown now; empty when nothing is shown.
func shown_title() -> String:
	return _title.text if visible else ""


## Moves the card on by `delta` seconds.
func advance(delta: float) -> void:
	_t += delta
	if _t >= RISE_S + HOLD_S + FALL_S:
		visible = false
		return
	var mid := size * Vector2(0.5, 0.3)
	_place_label(_title, mid + Vector2(0.0, -TITLE_PX * 1.9), ease_in(_t, 0.0))
	_place_label(_line, mid + Vector2(0.0, TEXT_PX * 1.1), ease_in(_t, 0.7))
	queue_redraw()


## How far a part that starts `late` seconds after the card is there (0..1),
## and gone again at the end.
static func ease_in(t: float, late: float) -> float:
	var up := smoothstep(late, late + RISE_S, t)
	return up * (1.0 - smoothstep(RISE_S + HOLD_S, RISE_S + HOLD_S + FALL_S, t))


func _place_label(label: Label, at: Vector2, there: float) -> void:
	label.modulate = Color(1.0, 1.0, 1.0, there)
	label.size = Vector2(size.x, 0.0)
	label.position = Vector2(0.0, at.y + (1.0 - there) * 6.0)


func _draw() -> void:
	var there := ease_in(_t, 0.2)
	if there <= 0.0:
		return
	var mid := size * Vector2(0.5, 0.3)
	var far := LINE_PX * smoothstep(0.0, RISE_S * 1.4, _t)
	var full := Color(_tint, 0.85 * there)
	var none := Color(_tint, 0.0)
	for side: float in [-1.0, 1.0]:
		var from := mid + Vector2(side * 20.0, 0.0)
		var to := mid + Vector2(side * (20.0 + far), 0.0)
		draw_polyline_colors([from, to], [full, none], 2.0, true)
	for k in 5:
		var a := TAU * k / 5.0 - PI * 0.5
		_petal(mid + Vector2.from_angle(a) * 7.5, a, 7.0 * there, full)
	draw_circle(mid, 2.2, Color(1.0, 0.93, 0.75, there))
	for k in PETALS:
		var own := fmod(float(k) * 0.618, 1.0)
		var t := _t - 0.4 - own * 2.6
		if t <= 0.0:
			continue
		var side := 1.0 if k % 2 == 0 else -1.0
		var at := mid + Vector2(side * (24.0 + own * LINE_PX * 0.7), 0.0)
		at += Vector2(t * (16.0 + 14.0 * own) + 9.0 * sin(t * 1.6 + k), t * (9.0 + 10.0 * own))
		var shine := there * minf(t, 1.0) * (1.0 - smoothstep(3.0, 6.0, t)) * 0.8
		_petal(at, t * (0.7 + own) + k, 4.6 + 2.6 * own, Color(_tint, shine))


## A petal; nothing while it is too small to have an area.
func _petal(at: Vector2, angle: float, long: float, colour: Color) -> void:
	if colour.a <= 0.01 or long <= 1.0:
		return
	var out := PackedVector2Array()
	for k in 9:
		var a := TAU * k / 9.0
		var p := Vector2(cos(a) * long, sin(a) * long * 0.55 * (1.0 + 0.35 * cos(a)))
		out.append(at + p.rotated(angle))
	draw_colored_polygon(out, colour)


func _label(px: int, spacing: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.spacing_glyph = spacing
	label.add_theme_font_override(&"font", font)
	label.add_theme_font_size_override(&"font_size", px)
	label.add_theme_color_override(&"font_shadow_color", Color(0.05, 0.03, 0.05, 0.45))
	label.add_theme_constant_override(&"shadow_outline_size", 8)
	label.add_theme_constant_override(&"shadow_offset_y", 1)
	add_child(label)
	return label
