class_name WorldRulesScreen
extends Control
## World rules at the start of a new game (18 §2 flow, 11 §7): one choice
## per preset of the "world_rules" tuning with its description (ui keys
## rules.<id> and rules.<id>.desc), the default preset selected, and
## Custom: a slider per number rule within its range (factors as ×n, the day
## length in real minutes per game day) and the on-death choice, starting
## from the default preset (Q-188). Begin hands the choice to
## App.rules_chosen; Back (button or the back intent) returns to the title.

const SCENE := "res://ui/world_rules_screen.tscn"
const WIDTH_PX := 640.0
const CHOICE_PX := 56.0
const BUTTON_PX := Vector2(160.0, 72.0)
## Number rules in screen order and their ui label keys.
const NUMBER_RULES := {
	"drain": "rules.drain",
	"cold": "rules.cold",
	"damage": "rules.damage",
	"yield": "rules.yield",
	"wear": "rules.wear",
	"gmin_real_s": "rules.day_length",
}
const DAY_GMIN := 1440.0
const STEP := 0.05

## The selected preset id.
var selected := ""
var choices := {}  # preset id -> Button
var begin_button := Button.new()
## Custom controls: rule -> HSlider, and the on-death choice.
var sliders := {}
var on_death := OptionButton.new()
var custom_box := VBoxContainer.new()
var back_button := Button.new()

var _rules := WorldRules.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if not _rules.setup(ContentDB.tuning("world_rules")):
		Log.error("rules", "; ".join(_rules.errors))
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = WIDTH_PX
	centre.add_child(box)
	box.add_child(_label("rules.title"))
	box.add_child(_label("rules.intro", true))
	var group := ButtonGroup.new()
	for id in _rules.presets():
		var b := Button.new()
		b.text = "rules." + id
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size.y = CHOICE_PX
		b.pressed.connect(select.bind(id))
		choices[id] = b
		box.add_child(b)
		box.add_child(_label("rules.%s.desc" % id, true))
	var custom := Button.new()
	custom.text = "rules.custom"
	custom.toggle_mode = true
	custom.button_group = group
	custom.custom_minimum_size.y = CHOICE_PX
	custom.pressed.connect(select.bind(WorldRules.CUSTOM))
	choices[WorldRules.CUSTOM] = custom
	box.add_child(custom)
	box.add_child(_label("rules.custom.desc", true))
	_build_custom()
	box.add_child(custom_box)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	back_button.text = "common.back"
	back_button.custom_minimum_size = BUTTON_PX
	begin_button.custom_minimum_size = BUTTON_PX
	back_button.pressed.connect(back)
	begin_button.text = "rules.begin"
	begin_button.pressed.connect(begin)
	row.add_child(back_button)
	row.add_child(begin_button)
	box.add_child(row)
	select(_rules.difficulty)
	InputRouter.intent.connect(_on_intent)
	if choices.has(selected):
		(choices[selected] as Button).grab_focus.call_deferred()


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)


## Selects preset `id` (unknown ids are ignored).
func select(id: String) -> void:
	if not choices.has(id):
		return
	selected = id
	(choices[id] as Button).button_pressed = true
	custom_box.visible = id == WorldRules.CUSTOM


## Starts the new game with the selected rules.
func begin() -> void:
	var values := custom_values() if selected == WorldRules.CUSTOM else {}
	App.rules_chosen({"difficulty": selected, "custom": values})


## The custom controls' values (rule -> value).
func custom_values() -> Dictionary:
	var out := {}
	for rule: String in sliders:
		out[rule] = (sliders[rule] as HSlider).value
	var choice: Variant = on_death.get_selected_metadata()
	if choice != null:
		out[WorldRules.ON_DEATH] = str(choice)
	return out


## One row per number rule (label, slider, value) and the on-death choice,
## set to the default preset's values; hidden until Custom is chosen.
func _build_custom() -> void:
	custom_box.visible = false
	var ranges: Dictionary = ContentDB.tuning("world_rules").get("ranges", {})
	for rule: String in NUMBER_RULES:
		if not ranges.has(rule):
			continue
		var r: Array = ranges[rule]
		var row := HBoxContainer.new()
		var name_label := _label(NUMBER_RULES[rule])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var slider := HSlider.new()
		slider.min_value = float(r[0])
		slider.max_value = float(r[1])
		slider.step = STEP
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var shown := Label.new()
		slider.value_changed.connect(func(v: float) -> void: shown.text = value_text(rule, v))
		slider.value = _rules.mult(rule)
		shown.text = value_text(rule, slider.value)
		sliders[rule] = slider
		row.add_child(name_label)
		row.add_child(slider)
		row.add_child(shown)
		custom_box.add_child(row)
	var death_row := HBoxContainer.new()
	var death_label := _label("rules.on_death")
	death_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	death_row.add_child(death_label)
	var choices_list: Array = ContentDB.tuning("world_rules").get("on_death_choices", [])
	for i in choices_list.size():
		on_death.add_item("rules.on_death.%s" % choices_list[i])
		on_death.set_item_metadata(i, str(choices_list[i]))
		if str(choices_list[i]) == _rules.on_death():
			on_death.select(i)
	death_row.add_child(on_death)
	custom_box.add_child(death_row)


## How `v` of `rule` reads: the day length in real minutes per game day,
## the rest as a factor.
func value_text(rule: String, v: float) -> String:
	if rule == "gmin_real_s":
		return tr("rules.day_length.value").format({"minutes": roundi(v * DAY_GMIN / 60.0)})
	return tr("rules.mult.value").format({"value": "%.2f" % v})


func back() -> void:
	App.show_title()


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind == &"press" and name == &"back" and is_inside_tree():
		back()


func _label(key: String, wrap := false) -> Label:
	var l := Label.new()
	l.text = key
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
