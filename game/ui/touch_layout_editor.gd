class_name TouchLayoutEditor
extends Control
## Arranging the touch buttons (18 §3.4): drag one to move it, pinch or use
## the sliders for its size and opacity, mirror everything for the left hand,
## or go back to the usual layout. A button stops where it would lie over
## another one, the zone of the stick, the belt or the box in the middle. All
## of it is kept in the settings touch_layout and left_handed.

signal closed

## The words of the buttons that come and go in the game.
const WORDS := {
	&"interact": "intent.interact",
	&"secondary": "action.place",
	&"drop": "action.drop",
	&"rotate_cw": "label.turn",
}
const BACK := Color(0.09, 0.1, 0.1, 1.0)
const ZONE := Color(1.0, 1.0, 1.0, 0.06)
const CHOSEN := Color(1.0, 0.85, 0.45, 0.95)
const SLIDER_PX := 260.0
const BUTTON_PX := 150.0

var buttons := TouchButtons.new()
## The button being changed, or &"".
var chosen := &""
var size_slider := HSlider.new()
var opacity_slider := HSlider.new()
var left_button := CheckButton.new()
var box: PanelContainer

## From the finger to the middle of the button it drags, or INF.
var _offset := Vector2.INF
## Touch index -> where it is, and what a pinch began with.
var _touches := {}
var _pinch_from := 0.0
var _pinch_size := 1.0
var _showing := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(buttons)
	box = PanelParts.box(self)
	box.get_parent().get_child(1).visible = false  # the plain ground is enough
	var column := PanelParts.column(box)
	PanelParts.label(column, "touch.title")
	PanelParts.label(column, "touch.help")
	_slider(column, "touch.size", size_slider, TouchButtons.SIZES)
	_slider(column, "touch.opacity", opacity_slider, TouchButtons.OPACITIES)
	left_button.text = "set.controls.left_handed"
	left_button.focus_mode = Control.FOCUS_NONE
	column.add_child(left_button)
	var row := PanelParts.row(column)
	PanelParts.action(row, "touch.reset", BUTTON_PX).pressed.connect(reset)
	PanelParts.action(row, "common.done", BUTTON_PX).pressed.connect(close)
	size_slider.value_changed.connect(func(v: float) -> void: _change(2, v))
	opacity_slider.value_changed.connect(func(v: float) -> void: _change(3, v))
	left_button.toggled.connect(_on_left)


func _slider(parent: Node, key: String, slider: HSlider, limits: Array[float]) -> void:
	var row := PanelParts.row(parent)
	PanelParts.label(row, key).custom_minimum_size.x = BUTTON_PX * 0.6
	slider.min_value = limits[0]
	slider.max_value = limits[1]
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(SLIDER_PX, InventoryUi.SLOT_PX * 0.5)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)


## Shows the buttons in the part `safe` of the screen.
func open(safe: Rect2) -> void:
	buttons.safe = safe
	buttons.shown = {}
	for intent: StringName in TouchButtons.LAYOUT:
		var key: String = TouchButtons.WORDS.get(intent, WORDS.get(intent, ""))
		buttons.shown[intent] = tr(key)
	left_button.set_pressed_no_signal(buttons.left_handed)
	choose(&"primary")


func close() -> void:
	Settings.save_file()
	closed.emit()


func reset() -> void:
	Settings.set_value("controls", "touch_layout", {})
	choose(chosen)


## Makes `intent`'s button the one the sliders change.
func choose(intent: StringName) -> void:
	chosen = intent
	var v := buttons.layout_of(intent)
	_showing = true
	size_slider.value = v[2]
	opacity_slider.value = v[3]
	_showing = false
	queue_redraw()


## A finger came down at `at`: takes the button there.
func grab(at: Vector2) -> void:
	var intent := buttons.button_at(at)
	if intent == &"":
		return
	choose(intent)
	_offset = buttons.middle(intent) - at


## Moves the button that was taken; each way by itself, so that it slides
## along what is in its way.
func drag(at: Vector2) -> void:
	if not _offset.is_finite():
		return
	var to := (at + _offset - buttons.safe.position) / buttons.safe.size
	if buttons.left_handed:
		to.x = 1.0 - to.x
	for axis in 2:
		var v := buttons.layout_of(chosen).duplicate()
		v[axis] = clampf(to[axis], 0.0, 1.0)
		_put(v)


func let_go() -> void:
	_offset = Vector2.INF


func _change(which: int, value: float) -> void:
	if _showing or chosen == &"":
		return
	var v := buttons.layout_of(chosen).duplicate()
	v[which] = value
	if not _put(v):
		choose(chosen)  # the slider goes back


## Gives the chosen button the layout `v` if there is room for it.
func _put(v: Array) -> bool:
	if not fits(chosen, v):
		return false
	var all: Dictionary = (Settings.get_value("controls", "touch_layout") as Dictionary).duplicate()
	all[String(chosen)] = v
	Settings.set_value("controls", "touch_layout", all)
	queue_redraw()
	return true


## Whether `intent`'s button is clear of everything else with the layout `v`.
func fits(intent: StringName, v: Array) -> bool:
	var before: Variant = buttons.changed.get(intent)
	buttons.changed[intent] = v
	var at := buttons.middle(intent)
	var r := buttons.radius(intent)
	var ok := buttons.safe.grow(0.5 - r).has_point(at)
	for zone: Rect2 in _taken():
		ok = ok and at.distance_to(at.clamp(zone.position, zone.end)) >= r
	for other: StringName in TouchButtons.LAYOUT:
		if other != intent:
			ok = ok and at.distance_to(buttons.middle(other)) > r + buttons.radius(other)
	if before == null:
		buttons.changed.erase(intent)
	else:
		buttons.changed[intent] = before
	return ok


## The parts of the screen that no button may cover.
func _taken() -> Array[Rect2]:
	var screen := get_viewport_rect().size
	var slot := screen.y * BeltRow.TOUCH_SLOT
	var belt := Rect2(0.0, 0.0, slot * 6.5, slot)
	belt.position = Vector2(screen.x * 0.5, screen.y * BeltRow.TOUCH_Y) - belt.size * 0.5
	var out: Array[Rect2] = [TouchControls.stick_zone(buttons.safe, buttons.left_handed), belt]
	if box.is_visible_in_tree() and box.size.x > 0.0:
		out.append(box.get_rect())
	return out


func _on_left(on: bool) -> void:
	Settings.set_value("controls", "left_handed", on)
	queue_redraw()


## One finger moves (it comes as the mouse), two change the size.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_LEFT:
			if b.pressed:
				grab(b.position)
			else:
				let_go()
	elif event is InputEventMouseMotion and _touches.size() < 2:
		drag((event as InputEventMouseMotion).position)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = t.position
		else:
			_touches.erase(t.index)
		if _touches.size() == 2:
			_pinch_from = _apart()
			_pinch_size = buttons.layout_of(chosen)[2]
	elif event is InputEventScreenDrag:
		_touches[(event as InputEventScreenDrag).index] = (event as InputEventScreenDrag).position
		if _touches.size() == 2 and _pinch_from > 0.0:
			size_slider.value = _pinch_size * _apart() / _pinch_from


func _apart() -> float:
	var at := _touches.values()
	return (at[0] as Vector2).distance_to(at[1])


func _draw() -> void:
	draw_rect(get_rect(), BACK)
	draw_rect(TouchControls.stick_zone(buttons.safe, buttons.left_handed), ZONE)
	if chosen != &"":
		var r := buttons.radius(chosen)
		draw_arc(buttons.middle(chosen), r * 1.08, 0.0, TAU, 48, CHOSEN, maxf(r * 0.05, 2.0), true)
