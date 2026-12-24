class_name BeltRow
extends Control
## The belt at the bottom of the screen (18 §4): a slot for each place on the
## belt with the item's icon, its count, a line for the life left of a tool
## and one for the water in a container; the held one stands higher. Larger
## on a touch screen, where TouchControls taps the slots. Not there while the
## belt is empty or a panel is open; fades with the "minimal HUD" (HudFade).

const REF_HEIGHT := 1080.0
const SLOT_PX := 72.0
## Side of a slot on touch and the row's middle, as shares of the height.
const TOUCH_SLOT := 0.1
const TOUCH_Y := 0.91
const GAP_PX := 8.0
const MARGIN_PX := 24.0
const RAISED_PX := 8.0
const LINE_PX := 4.0
const FONT_PX := 15
const PAD := 0.12
const BACK := Color(0.05, 0.05, 0.05, 0.42)
const BACK_HELD := Color(0.2, 0.2, 0.18, 0.62)
const RIM := Color(1.0, 1.0, 1.0, 0.22)
const RIM_HELD := Color(1.0, 0.95, 0.8, 0.85)
const TEXT := Color(1.0, 1.0, 1.0, 0.92)
const FAINT := Color(1.0, 1.0, 1.0, 0.45)
const TRACK := Color(1.0, 1.0, 1.0, 0.16)
const LIFE := Color(0.86, 0.84, 0.74, 0.95)
const WORN := Color(0.95, 0.55, 0.25, 0.95)
const WATER := Color(0.45, 0.7, 0.95, 0.95)
## Below this share of its life a tool's line turns to WORN.
const LOW := 0.2

var player: Player
var fade := HudFade.new()

var _state := []


## The row among the children of `ui`, made when there is none yet, for
## `whose` belt.
static func add_to(ui: Node, whose: Player) -> BeltRow:
	var row := ui.get_node_or_null("BeltRow") as BeltRow
	if row == null:
		row = BeltRow.new()
		row.name = "BeltRow"
		row.fade.configure(ContentDB.tuning("hud"))
		ui.add_child(row)
		ui.move_child(row, 0)  # under every panel
	row.player = whose
	return row


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # to go when the game is paused
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	advance(delta, Settings.get_value("gameplay", "minimal_hud") == true)


## Looks at the belt again after `delta` seconds; `minimal`: fades when still.
func advance(delta: float, minimal: bool) -> void:
	visible = UiState.playing() and _filled()
	if not visible:
		return
	var now := [player.held_slot, InputRouter.device, get_viewport_rect().size]
	for i in player.inventory.belt_slots:
		var s: ItemStack = player.inventory.slots[i]
		if s != null:
			now.append_array([i, s.def.id, s.n, s.dur, s.liters])
	modulate.a = fade.step(now, delta, minimal)
	if now != _state:
		_state = now
		queue_redraw()


func _filled() -> bool:
	if not is_instance_valid(player) or player.inventory == null:
		return false
	for i in player.inventory.belt_slots:
		if player.inventory.slots[i] != null:
			return true
	return false


## Where slot `i` is on the screen; the held one is higher.
func slot_rect(i: int) -> Rect2:
	var screen := get_viewport_rect().size
	var px := screen.y / REF_HEIGHT
	var touch := InputRouter.device == InputRouter.Device.TOUCH
	var side := screen.y * TOUCH_SLOT if touch else SLOT_PX * px
	var gap := GAP_PX * px
	var count := player.inventory.belt_slots
	var left := (screen.x - count * side - (count - 1) * gap) * 0.5
	var top := screen.y - MARGIN_PX * px - side
	if touch:
		top = screen.y * TOUCH_Y - side * 0.5
	if i == player.held_slot:
		top -= RAISED_PX * px
	return Rect2(left + i * (side + gap), top, side, side)


## The slot at `at`, or -1.
func slot_at(at: Vector2) -> int:
	if visible and is_instance_valid(player):
		for i in player.inventory.belt_slots:
			if slot_rect(i).has_point(at):
				return i
	return -1


## Share of the life of the tool `s` that is left, or -1 for anything else.
static func life_of(s: ItemStack) -> float:
	if s.def.tool == null or s.def.tool.durability <= 0:
		return -1.0
	return clampf(float(s.dur) / s.def.tool.durability, 0.0, 1.0)


func _draw() -> void:
	if not is_instance_valid(player):
		return
	for i in player.inventory.belt_slots:
		_draw_slot(i, slot_rect(i), player.inventory.slots[i])


func _draw_slot(i: int, r: Rect2, s: ItemStack) -> void:
	var px := get_viewport_rect().size.y / REF_HEIGHT
	var held := i == player.held_slot
	var box := StyleBoxFlat.new()
	box.bg_color = BACK_HELD if held else BACK
	box.border_color = RIM_HELD if held else RIM
	box.set_border_width_all(maxi(roundi((2.0 if held else 1.0) * px), 1))
	box.set_corner_radius_all(roundi(6.0 * px))
	draw_style_box(box, r)
	var font := get_theme_default_font()
	var size_px := roundi(FONT_PX * px * r.size.y / (SLOT_PX * px))
	var pad := r.size.x * PAD
	if InputRouter.device == InputRouter.Device.KEYBOARD_MOUSE:
		var at := r.position + Vector2(pad * 0.6, font.get_ascent(size_px) + pad * 0.2)
		draw_string(font, at, str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, FAINT)
	if s == null:
		return
	var icon := InventoryUi.icon_of(s)
	if icon != null:
		draw_texture_rect(icon, r.grow(-pad), false)
	else:
		var at := r.position + Vector2(pad, r.size.y * 0.55)
		var wide := r.size.x - pad * 2.0
		draw_string(font, at, tr(s.def.name_key), HORIZONTAL_ALIGNMENT_CENTER, wide, size_px, TEXT)
	if s.n > 1:
		var at := Vector2(r.position.x + pad, r.end.y - pad * 0.8)
		var wide := r.size.x - pad * 1.6
		draw_string(font, at, str(s.n), HORIZONTAL_ALIGNMENT_RIGHT, wide, size_px, TEXT)
	var life := life_of(s)
	if life >= 0.0:
		_draw_line(r, px, life, WORN if life < LOW else LIFE)
	elif WaterRules.capacity(s) > 0.0:
		_draw_line(r, px, s.liters / WaterRules.capacity(s), WATER)


## A line along the bottom of slot `r`, filled to `share`.
func _draw_line(r: Rect2, px: float, share: float, color: Color) -> void:
	var pad := r.size.x * PAD
	var line := Rect2(r.position.x + pad, r.end.y - 9.0 * px, r.size.x - pad * 2.0, LINE_PX * px)
	draw_rect(line, TRACK)
	draw_rect(
		Rect2(line.position, Vector2(line.size.x * clampf(share, 0.0, 1.0), line.size.y)), color
	)
