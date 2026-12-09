class_name SleepPanel
extends Control
## The sleep choice (13 §6, §9): the place's quality (good, fair, rough),
## "Sleep until morning" and "Rest N h" (N from 1 to the longest rest).
## Choosing emits chosen(place, hours), hours −1 for until morning, and
## closes. While open the UI state is PANEL(KIND) and the tree is paused;
## back closes it.

signal chosen(place: Dictionary, hours: float)

const KIND := &"sleep"

var quality_label: Label
var morning_button: Button
var hours_slider: HSlider
var rest_button: Button
var place := {}


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = InventoryUi.DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = InventoryUi.PANEL_BG
	style.set_corner_radius_all(InventoryUi.CORNER_PX)
	style.set_content_margin_all(InventoryUi.PAD_PX)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	panel.add_child(rows)
	var title := Label.new()
	title.text = "sleep.title"
	rows.add_child(title)
	quality_label = Label.new()
	rows.add_child(quality_label)
	morning_button = _button("sleep.until_morning")
	morning_button.pressed.connect(func() -> void: _choose(-1.0))
	rows.add_child(morning_button)
	hours_slider = HSlider.new()
	hours_slider.min_value = 1.0
	hours_slider.step = 1.0
	hours_slider.custom_minimum_size.x = 200.0
	hours_slider.value_changed.connect(func(_v: float) -> void: _show_hours())
	rows.add_child(hours_slider)
	rest_button = _button("")
	rest_button.pressed.connect(func() -> void: _choose(hours_slider.value))
	rows.add_child(rest_button)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Opens the choice for `at` ({kind, uid, pos, enclosure}) with the place's
## quality text key `quality_key` and rests up to `max_hours`.
func open_for(at: Dictionary, quality_key: String, max_hours: int) -> void:
	if visible or not UiState.playing():
		return
	place = at
	quality_label.text = "%s: %s" % [tr("sleep.quality"), tr(quality_key)]
	hours_slider.max_value = maxf(float(max_hours), 1.0)
	hours_slider.value = minf(8.0, hours_slider.max_value)
	_show_hours()
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true
	_focus.call_deferred(morning_button)


func close() -> void:
	if not visible:
		return
	hide()
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


func _choose(hours: float) -> void:
	var at := place
	close()
	chosen.emit(at, hours)


func _show_hours() -> void:
	rest_button.text = tr("sleep.rest").format({"hours": int(hours_slider.value)})


## Focuses `b` if it is still shown (the panel may be gone by then).
func _focus(b: Button) -> void:
	if b.is_inside_tree() and b.is_visible_in_tree():
		b.grab_focus()


func _button(key: String) -> Button:
	var b := Button.new()
	b.text = key
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	return b


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind == &"press" and visible and UiState.panel == KIND and name == &"back":
		close()
