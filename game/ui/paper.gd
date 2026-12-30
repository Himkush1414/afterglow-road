class_name Paper
extends RefCounted
## The look of what is on the pages of the book: ink on paper in a serif face,
## thin ink frames, and buttons that stay readable when they are of no use at
## the moment.

const SHEET := BookText.SIZE
const SIDE := 62.0
const TOP := 52.0
const INK := BookText.INK
const SOFT := Color(0.17, 0.12, 0.08, 0.68)
const FAINT := BookText.FAINT
const RED := BookText.LOW
const GREEN := Color(0.16, 0.36, 0.13)
const EMBER := Color(0.71, 0.33, 0.09)
const TITLE_PX := 50
const TEXT_PX := 27
const SMALL_PX := 22
const GAP := 10

static var _theme: Theme


## The theme of every page.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	var face := SystemFont.new()
	face.font_names = PackedStringArray(BookText.FACES)
	face.generate_mipmaps = true
	t.default_font = face
	t.default_font_size = TEXT_PX
	for kind: StringName in [&"Label", &"Button"]:
		t.set_color(&"font_color", kind, INK)
	for state: StringName in [&"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		t.set_color(state, &"Button", INK)
	t.set_color(&"font_disabled_color", &"Button", FAINT)
	t.set_stylebox(&"normal", &"Button", box(Color(INK, 0.5), Color(INK, 0.05)))
	t.set_stylebox(&"hover", &"Button", box(INK, Color(INK, 0.13)))
	t.set_stylebox(&"pressed", &"Button", box(EMBER, Color(EMBER, 0.2)))
	t.set_stylebox(&"focus", &"Button", box(EMBER, Color(0, 0, 0, 0), 3))
	t.set_stylebox(&"disabled", &"Button", box(Color(INK, 0.2), Color(0, 0, 0, 0)))
	t.set_stylebox(&"background", &"ProgressBar", box(Color(INK, 0.5), Color(0, 0, 0, 0)))
	t.set_stylebox(&"fill", &"ProgressBar", box(Color(INK, 0.0), Color(EMBER, 0.75)))
	t.set_stylebox(&"panel", &"PanelContainer", box(Color(INK, 0.35), Color(INK, 0.04)))
	_theme = t
	return t


static func box(line: Color, fill: Color, wide := 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = line
	s.set_border_width_all(wide)
	s.set_corner_radius_all(7)
	s.content_margin_left = 14.0
	s.content_margin_right = 14.0
	s.content_margin_top = 7.0
	s.content_margin_bottom = 7.0
	return s


static func label(on: Node, text: String, px := TEXT_PX, ink := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", px)
	l.add_theme_color_override(&"font_color", ink)
	on.add_child(l)
	return l


## Text that runs over several lines.
static func text(on: Node, words: String, px := TEXT_PX, ink := INK) -> Label:
	var l := label(on, words, px, ink)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func button(on: Node, words: String, todo: Callable, px := TEXT_PX) -> Button:
	var b := Button.new()
	b.text = words
	b.add_theme_font_size_override(&"font_size", px)
	b.pressed.connect(todo)
	on.add_child(b)
	return b


## A button that is of no use now, but still says why when it is pressed.
static func fade(b: Button, faded: bool) -> void:
	b.modulate.a = 0.42 if faded else 1.0


static func picture(on: Node, what: Texture2D, px: float) -> TextureRect:
	var r := TextureRect.new()
	r.texture = what
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(r)
	return r


static func row(on: Node, gap := GAP) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override(&"separation", gap)
	on.add_child(r)
	return r


static func column(on: Node, gap := GAP) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override(&"separation", gap)
	on.add_child(c)
	return c


static func rule(on: Node) -> void:
	var line := ColorRect.new()
	line.color = FAINT
	line.custom_minimum_size = Vector2(0.0, 2.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(line)


## The writing area of a page: inside its margins, away from the spine.
static func area(on: Control) -> VBoxContainer:
	var c := column(on)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = SIDE
	c.offset_right = -SIDE
	c.offset_top = TOP
	c.offset_bottom = -TOP
	return c
