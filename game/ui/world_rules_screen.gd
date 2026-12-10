class_name WorldRulesScreen
extends Control
## World rules at the start of a new game (18 §2 flow, 11 §7): one choice
## per preset of the "world_rules" tuning with its description (ui keys
## rules.<id> and rules.<id>.desc), the default preset selected. Begin hands
## the choice to App.rules_chosen; Back (button or the back intent) returns
## to the title.

const SCENE := "res://ui/world_rules_screen.tscn"
const WIDTH_PX := 640.0
const CHOICE_PX := 56.0
const BUTTON_PX := Vector2(160.0, 72.0)

## The selected preset id.
var selected := ""
var choices := {}  # preset id -> Button
var begin_button := Button.new()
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


## Starts the new game with the selected rules.
func begin() -> void:
	App.rules_chosen({"difficulty": selected, "custom": {}})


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
