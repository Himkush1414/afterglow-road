class_name HeldHints
extends Control
## What the keys do with the thing in the hand, always in sight above the belt
## while something is held: its name, then "[LMB] Strike it  [G] Drop". The
## lines come from ItemUse.hints. On a touch screen the buttons say it.

## Height of the row's middle as a share of the screen.
const Y := 0.862
const REF_HEIGHT := 1080.0
const FONT_PX := 19
const GAP_PX := 26
const KEY_BACK := Color(0.05, 0.05, 0.05, 0.6)
const KEY_RIM := Color(1.0, 1.0, 1.0, 0.45)
const NAME := Color(1.0, 0.9, 0.7)

var player: Player
## [name, [[intent, text key], ...]] shown now.
var shown := []

var _row := HBoxContainer.new()


## The hints among the children of `ui`, made when there are none yet, for
## what `whose` holds.
static func add_to(ui: Node, whose: Player) -> HeldHints:
	var out := ui.get_node_or_null("HeldHints") as HeldHints
	if out == null:
		out = HeldHints.new()
		out.name = "HeldHints"
		ui.add_child(out)
		ui.move_child(out, 0)  # under every panel
	out.player = whose
	return out


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # to go when the game is paused
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)


func _process(_delta: float) -> void:
	refresh()


## Looks again at what is held.
func refresh() -> void:
	var touch := InputRouter.device == InputRouter.Device.TOUCH
	visible = UiState.playing() and not touch and is_instance_valid(player)
	if not visible:
		return
	var lines := ItemUse.hints(player)
	var s := player.held_stack
	var size_px := get_viewport_rect().size.y / REF_HEIGHT
	var now := [s.def.name_key if s != null else "", lines, InputRouter.device, size_px]
	if now != shown:
		shown = now
		_build(size_px)
	_row.reset_size()
	var screen := get_viewport_rect().size
	_row.position = Vector2((screen.x - _row.size.x) * 0.5, screen.y * Y - _row.size.y * 0.5)


## The words of the row, for tests: ["[key] what it does", ...].
func words() -> PackedStringArray:
	var out := PackedStringArray()
	for line: Array in shown[1] if shown.size() > 1 else []:
		out.append("[%s] %s" % [InputRouter.glyph_text(line[0]), tr(line[1])])
	return out


func _build(px: float) -> void:
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	_row.add_theme_constant_override(&"separation", roundi(GAP_PX * px))
	if (shown[1] as Array).is_empty():
		return
	if shown[0] != "":
		_row.add_child(_text(tr(shown[0]), NAME, px, null))
	for line: Array in shown[1]:
		var pair := HBoxContainer.new()
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_theme_constant_override(&"separation", roundi(8 * px))
		var box := StyleBoxFlat.new()
		box.bg_color = KEY_BACK
		box.border_color = KEY_RIM
		box.set_border_width_all(1)
		box.set_corner_radius_all(roundi(5 * px))
		box.content_margin_left = 9 * px
		box.content_margin_right = 9 * px
		pair.add_child(_text(InputRouter.glyph_text(line[0]), Color.WHITE, px, box))
		pair.add_child(_text(tr(line[1]), Color.WHITE, px, null))
		_row.add_child(pair)


func _text(text: String, colour: Color, px: float, box: StyleBox) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", roundi(FONT_PX * px))
	label.add_theme_color_override(&"font_color", colour)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.65))
	label.add_theme_constant_override(&"outline_size", roundi(4 * px))
	if box != null:
		label.add_theme_stylebox_override(&"normal", box)
	return label
