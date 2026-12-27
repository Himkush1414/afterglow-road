class_name ControlLabels
extends Control
## Names of the controls, each shown once until it was used (18 §3.5): the game
## has no tutorial. A small row above the belt, "[W A S D] Move"; on a touch
## screen only moving and looking, where the thumbs go, since the buttons carry
## their words. What was used is kept per device in controls.labels_seen.

## In the order they are shown; at most MAX at a time.
const ALL: Array[String] = [
	"move", "look", "bag", "belt", "use", "jump", "sprint", "build", "journal", "rest"
]
const ON_TOUCH: Array[String] = ["move", "look"]
const TEXTS := {
	"move": "label.move",
	"look": "label.look",
	"bag": "label.bag",
	"belt": "label.belt",
	"use": "label.use",
	"jump": "label.jump",
	"sprint": "label.sprint",
	"build": "label.build",
	"journal": "intent.journal",
	"rest": "label.rest",
}
## The intent whose key stands before the name, and whose press uses it up.
const INTENTS := {
	"bag": &"inventory",
	"belt": &"belt_1",
	"use": &"primary",
	"jump": &"jump",
	"sprint": &"sprint",
	"build": &"build",
	"journal": &"journal",
}
## The intent that has to be held; doing it, not the press, uses the label up.
const HELD := {"rest": &"crouch"}
const WAYS: Array[StringName] = [&"move_forward", &"move_left", &"move_back", &"move_right"]
const MAX := 2
## Moving and looking count as known after this long.
const KNOWN_S := 2.0
## Jogging this long shows sprinting, standing against something this long
## shows jumping, playing this long shows the journal, standing still this
## long shows sitting down.
const JOG_S := 30.0
const STUCK_S := 0.7
const JOURNAL_S := 120.0
const STILL_S := 5.0
const STUCK_MS := 0.4
## Height of the row, and where the words stand on a touch screen, as shares
## of the screen.
const Y := 0.835
const MOVE_AT := Vector2(0.2, 0.68)
const LOOK_AT := Vector2(0.62, 0.45)
const FONT_PX := 18
const GAP_PX := 36
const KEY_BACK := Color(0.05, 0.05, 0.05, 0.55)
const KEY_RIM := Color(1.0, 1.0, 1.0, 0.45)

var player: Player
## Ids of the labels that wait to be used, in no order.
var due := {}
## Ids shown now.
var shown: Array[String] = []

var _row := Control.new()
var _seen: Array = []
var _device := -1
## Seconds spent on the things above.
var _spent := {}
var _view := Vector2.ZERO


## The labels among the children of `ui`, made when there are none yet, for
## `whose` controls; `crafting` tells of pieces one can build.
static func add_to(ui: Node, whose: Player, crafting: Crafting) -> ControlLabels:
	var out := ui.get_node_or_null("ControlLabels") as ControlLabels
	if out == null:
		out = ControlLabels.new()
		out.name = "ControlLabels"
		ui.add_child(out)
		ui.move_child(out, 0)  # under every panel
	out.player = whose
	whose.message.connect(out._on_message)
	if crafting != null and not crafting.learned.is_connected(out._on_learned):
		crafting.learned.connect(out._on_learned)
	return out


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # to go when the game is paused
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)
	due = {"move": true, "look": true}


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	InputRouter.intent.disconnect(_on_intent)


func _process(delta: float) -> void:
	advance(delta)


## Whether the control was used on this device.
func knows(id: String) -> bool:
	return id in _seen


## Looks what the player does in `delta` seconds and what to show for it.
func advance(delta: float) -> void:
	visible = UiState.playing()
	if not visible:
		return
	if InputRouter.device != _device:
		_device = InputRouter.device
		_seen = _all_seen().get(str(_device), [])
		shown = [""]  # the keys differ even if the names do not
	if _seen.size() < ALL.size():
		_watch(delta)
	var now: Array[String] = []
	for id: String in ON_TOUCH if _device == InputRouter.Device.TOUCH else ALL:
		if due.has(id) and not knows(id) and now.size() < MAX:
			now.append(id)
	if now != shown:
		shown = now
		_build()
	_place()


func _watch(delta: float) -> void:
	var goes := InputRouter.move_vector() != Vector2.ZERO
	if _for("move", goes, delta, KNOWN_S):
		learn("move")
	if goes:
		_spent["still"] = 0.0
		due.erase("rest")
	elif knows("move") and _for("still", true, delta, STILL_S):
		due["rest"] = true
	if is_instance_valid(player) and player.rest.resting():
		learn("rest")
	if not is_instance_valid(player) or player.motor == null or player.cam == null:
		return
	var view := Vector2(player.cam.yaw, player.cam.pitch)
	if _for("look", view != _view, delta, KNOWN_S):
		learn("look")
	_view = view
	var speed := Vector2(player.motor.velocity.x, player.motor.velocity.z).length()
	if player.motor.sprinting:
		learn("sprint")
	elif _for("jog", goes and speed > STUCK_MS, delta, JOG_S):
		due["sprint"] = true
	if not goes or speed > STUCK_MS:
		_spent["stuck"] = 0.0
	if _for("stuck", goes and speed <= STUCK_MS, delta, STUCK_S):
		due["jump"] = true
	if _for("play", true, delta, JOURNAL_S):
		due["journal"] = true
	for i in player.inventory.belt_slots:
		if player.inventory.slots[i] != null:
			due["belt"] = true
	if player.held_slot >= 0:
		learn("belt")
		if player.held_stack.def.tool != null:
			due["use"] = true


## Adds `delta` to the time spent on `what` while `on`; true once it is `s`.
func _for(what: String, on: bool, delta: float, s: float) -> bool:
	if on:
		_spent[what] = float(_spent.get(what, 0.0)) + delta
	return float(_spent.get(what, 0.0)) >= s


## The control `id` was used on this device: its label never comes again.
func learn(id: String) -> void:
	if knows(id) or _device < 0:
		return
	var all := _all_seen()
	_seen = _seen.duplicate()
	_seen.append(id)
	all[str(_device)] = _seen
	Settings.set_value("controls", "labels_seen", all)
	Settings.save_file()


func _all_seen() -> Dictionary:
	return Settings.get_value("controls", "labels_seen")


func _on_message(key: String, _args: Dictionary) -> void:
	if key == "msg.gain":
		due["bag"] = true


func _on_learned(recipe: RecipeDef) -> void:
	if recipe.station == RecipeDef.BUILDING:
		due["build"] = true


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind == &"release" or not visible:
		return
	for id: String in INTENTS:
		if INTENTS[id] == name and due.has(id):
			learn(id)


## The key or keys of the control `id` on this device, or "".
func keys_of(id: String) -> String:
	if _device == InputRouter.Device.TOUCH:
		return ""
	if id == "look":
		if _device == InputRouter.Device.KEYBOARD_MOUSE:
			return tr("label.look.mouse")
		return InputRouter.glyph_text(&"look_left")
	if id == "move":
		var keys := PackedStringArray()
		for way in WAYS:
			var key := InputRouter.glyph_text(way)
			if not key in keys:
				keys.append(key)
		return " ".join(keys)
	if id == "belt" and _device == InputRouter.Device.GAMEPAD:
		return InputRouter.glyph_text(&"belt_next")
	return InputRouter.glyph_text(HELD.get(id, INTENTS.get(id)))


func _build() -> void:
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	for id in shown:
		var pair := HBoxContainer.new()
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_theme_constant_override(&"separation", 10)
		var keys := keys_of(id)
		if keys != "":
			var box := StyleBoxFlat.new()
			box.bg_color = KEY_BACK
			box.border_color = KEY_RIM
			box.set_border_width_all(1)
			box.set_corner_radius_all(5)
			box.content_margin_left = 10
			box.content_margin_right = 10
			box.content_margin_top = 3
			box.content_margin_bottom = 3
			pair.add_child(_text(keys, box))
		pair.add_child(_text(tr(TEXTS[id]), null))
		_row.add_child(pair)


func _text(text: String, box: StyleBox) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", FONT_PX)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.6))
	label.add_theme_constant_override(&"outline_size", 4)
	if box != null:
		label.add_theme_stylebox_override(&"normal", box)
	return label


## The row above the belt; on touch each word stands where its thumb goes.
func _place() -> void:
	var screen := get_viewport_rect().size
	var wide := GAP_PX * (_row.get_child_count() - 1.0)
	for pair: Control in _row.get_children():
		pair.reset_size()
		wide += pair.size.x
	var x := (screen.x - wide) * 0.5
	for i in _row.get_child_count():
		var pair := _row.get_child(i) as Control
		pair.position = Vector2(x, screen.y * Y - pair.size.y * 0.5)
		x += pair.size.x + GAP_PX
		if _device == InputRouter.Device.TOUCH:
			var at := MOVE_AT if shown[i] == "move" else LOOK_AT
			if Settings.get_value("controls", "left_handed"):
				at.x = 1.0 - at.x
			pair.position = screen * at - pair.size * 0.5
