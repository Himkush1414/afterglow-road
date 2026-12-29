class_name DevTools
extends Control
## The developer's keys and the location panel of ExploreMode: where the
## player is, a view from above, flying, time and weather, marking spots, and
## a tool to try trees with that does not wear out. Only added while
## ExploreMode is on; the game itself does not know it.

const HELP := """F1  show or hide this list
F2  view from above (mouse turns, wheel zooms, WASD moves, Enter goes there)
F3  fly (WASD, Space up, Ctrl down, Shift faster)
F4  mark a spot: first corner, then the other corner (copied, and kept in a file)
F5 / F6  one hour back / on      F7  stop or run the time
F8  next weather
F9  walking speed 1x, 2x, 4x
F10  tool into the hand or away      X  put away what is held
M  large map: click a place to go there, the wheel zooms
PgUp / PgDn  previous / next place      Home  back to the start"""
const KEYS := {
	KEY_F1: &"help",
	KEY_F2: &"above",
	KEY_F3: &"fly",
	KEY_F4: &"mark",
	KEY_F5: &"earlier",
	KEY_F6: &"later",
	KEY_F7: &"stop_time",
	KEY_F8: &"weather",
	KEY_F9: &"speed",
	KEY_F10: &"tool",
	KEY_PAGEUP: &"place_before",
	KEY_PAGEDOWN: &"place_after",
	KEY_HOME: &"start",
	KEY_ENTER: &"go",
	KEY_KP_ENTER: &"go",
}
const FLY_MS := 14.0
const FLY_FAST := 5.0
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const LOOK_S := 0.1
const NOTE_S := 6.0

var game: Game
var notes := SpotNotes.new()
var above := BirdView.new()
var flying := false

var _panel := Label.new()
var _help := Label.new()
var _wait := 0.0
var _note := ""
var _note_s := 0.0
var _place := -1
## The tool was given.
var _given := false
var _places: Array = []


## Adds the tools to the UI of `game` (once); nothing when the mode is off.
static func add_to(on: Game) -> void:
	var ui := on.get_node(^"UI")
	if not ExploreMode.on() or ui.has_node(^"DevTools"):
		return
	var out := DevTools.new()
	out.name = "DevTools"
	out.game = on
	ui.add_child(out)
	ui.move_child(out, 0)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for l: Label in [_panel, _help]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", 17)
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		add_child(l)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_left = 18.0
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help.offset_left = 18.0
	_help.offset_bottom = -18.0
	_help.text = HELP
	above.name = "BirdView"
	above.ground = game.world.height_at
	add_child(above)
	var doc: Variant = JSON.parse_string(game.world.read_text("pois.json"))
	_places = (doc as Dictionary).get("pois", []) if doc is Dictionary else []


func _unhandled_input(event: InputEvent) -> void:
	if not UiState.playing() or game.player == null or not event.is_pressed():
		return
	if event is InputEventMouseButton and is_above():
		var b := (event as InputEventMouseButton).button_index
		if b == MOUSE_BUTTON_WHEEL_UP or b == MOUSE_BUTTON_WHEEL_DOWN:
			above.zoom(-1.0 if b == MOUSE_BUTTON_WHEEL_UP else 1.0)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and not event.is_echo():
		var what: StringName = KEYS.get((event as InputEventKey).physical_keycode, &"")
		if what != &"":
			act(what)
			get_viewport().set_input_as_handled()


## Does what a key asks for; also for tests.
func act(what: StringName) -> void:
	match what:
		&"help":
			_help.visible = not _help.visible
		&"above":
			look_from_above(not is_above())
		&"fly":
			fly(not flying)
		&"mark":
			_mark()
		&"earlier":
			_shift_time(-60.0)
		&"later":
			_shift_time(60.0)
		&"stop_time":
			game.clock.paused = not game.clock.paused
		&"weather":
			_next_weather()
		&"speed":
			var k := SPEEDS.find(game.player.motor.boost)
			game.player.motor.boost = SPEEDS[(k + 1) % SPEEDS.size()]
			_say("speed %.0fx" % game.player.motor.boost)
		&"tool":
			if game.player.held_stack != null:
				game.player.belt.stow()
			else:
				_hand_tool()
		&"place_before":
			_to_place(-1)
		&"place_after":
			_to_place(1)
		&"start":
			go_to(game.start_position())
		&"go":
			if is_above():
				go_to(above.focus)


func is_above() -> bool:
	return above.current


## The view from above; the player stands still meanwhile.
func look_from_above(on: bool) -> void:
	if on == is_above():
		return
	var p := game.player
	p.reads_input = not on
	p.cam.reads_input = not on
	p.motor.move = Vector2.ZERO
	if on:
		above.begin(p.motor.global_position, p.cam.yaw, p.cam)
	else:
		above.end(p.cam)


## Flying: the body does not fall nor touch anything.
func fly(on: bool) -> void:
	flying = on
	var p := game.player
	p.motor.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	p.body.visible = not on
	p.motor.put(p.motor.global_position)
	_say("flying" if on else "on foot")


## A click on the large map goes there. Every new player gets a new map.
func _watch_map() -> void:
	var map := game.get_node_or_null(^"UI/ReliefMap") as ReliefMap
	if map == null or map.picks:
		return
	map.picks = true
	map.picked.connect(
		func(at: Vector2) -> void: go_to(game.world.map_to_world(Vector3(at.x, 0.0, at.y)))
	)


## Puts the player on the ground at engine position `at` and back in view.
func go_to(at: Vector3) -> void:
	look_from_above(false)
	at.y = game.world.height_at(at.x, at.z) + Game.SPAWN_LIFT_M
	var top := game.water.surface_y(at)
	at.y = maxf(at.y, top - 1.0)  # swimming, not on the bed
	game.player.motor.put(at)


func _physics_process(delta: float) -> void:
	if not flying or is_above() or not UiState.playing():
		return
	var p := game.player
	var m := InputRouter.move_vector()
	var way := p.cam.global_basis * Vector3(m.x, 0.0, m.y)
	way.y += (
		float(Input.is_action_pressed(&"jump")) - float(Input.is_action_pressed(&"crouch_hold"))
	)
	var speed := FLY_MS * p.motor.boost
	if Input.is_action_pressed(&"sprint"):
		speed *= FLY_FAST
	var at := p.motor.global_position + way * speed * delta
	at.y = maxf(at.y, game.world.height_at(at.x, at.z) - 1.0)
	p.motor.velocity = Vector3.ZERO
	p.motor.global_position = at


func _process(delta: float) -> void:
	_watch_map()
	_note_s -= delta
	_wait -= delta
	if _wait > 0.0 or game.player == null:
		return
	_wait = LOOK_S
	_give_tool()
	_panel.text = panel_text()


## The location panel: position, direction and what the keys changed.
func panel_text() -> String:
	var p := game.player
	var at := above.focus if is_above() else p.motor.global_position
	var m := game.world.world_to_map(at)
	var deg := SpotNotes.bearing(above.turn if is_above() else p.cam.yaw)
	var rows: PackedStringArray = [
		"X  %.1f" % m.x,
		"Z  %.1f" % m.z,
		"height  %.1f" % m.y,
		"direction  %.0f°  %s" % [deg, SpotNotes.compass(deg)],
		(
			"time  %02d:%02d%s"
			% [game.clock.hour, game.clock.minute(), "  (stopped)" if game.clock.paused else ""]
		),
		"weather  %s" % game.weather.state,
		"%d fps" % Engine.get_frames_per_second(),
	]
	if is_above():
		rows.append("from %.0f m" % above.away_m)
	if notes.from != null:
		var a: Vector3 = notes.from
		rows.append("area  %.0f x %.0f m, F4 ends it" % [absf(a.x - m.x), absf(a.z - m.z)])
	if _note_s > 0.0:
		rows.append(_note)
	return "\n".join(rows)


## Gives the tool the content names once, when the bag has none; it is put away
## and taken out like any other.
func _give_tool() -> void:
	var def := ContentDB.item(StringName(ContentDB.tuning("explore").get("tool", "")))
	if _given or def == null:
		return
	_given = true
	game.player.tools.use.wear = 0.0
	if game.player.inventory.count_of(def.id) == 0:
		_hand_tool()


## Takes that tool in hand, a new one when the bag has none.
func _hand_tool() -> void:
	var p := game.player
	var def := ContentDB.item(StringName(ContentDB.tuning("explore").get("tool", "")))
	if def == null or p.held_stack != null:
		return
	if p.inventory.count_of(def.id) == 0:
		p.inventory.take(ItemStack.of(def), true)
	for i in p.inventory.slots.size():
		var s: ItemStack = p.inventory.slots[i]
		if s != null and s.def == def:
			p.hold_stack(s, i)
			return


func _mark() -> void:
	var p := game.player
	var at := above.focus if is_above() else p.motor.global_position
	var deg := SpotNotes.bearing(above.turn if is_above() else p.cam.yaw)
	var line := notes.mark(game.world.world_to_map(at), deg)
	if line == "":
		_say("first corner: go to the other corner and press F4")
		return
	DisplayServer.clipboard_set(line)
	_say(line + "\ncopied")


func _shift_time(minutes: float) -> void:
	game.clock.set_now(maxf(game.clock.now_gmin + minutes, 0.0))


func _next_weather() -> void:
	var ids := game.weather.state_ids()
	if ids.is_empty():
		return
	var id := ids[(ids.find(game.weather.state) + 1) % ids.size()]
	game.weather.force(id, game.clock.now_gmin)


func _to_place(step: int) -> void:
	if _places.is_empty():
		return
	_place = (
		posmod(_place + step, _places.size()) if _place >= 0 or step > 0 else _places.size() - 1
	)
	var at: Dictionary = _places[_place]
	go_to(game.world.map_to_world(Vector3(float(at.x), 0.0, float(at.z))))
	_say(String(at.id).replace("_", " "))


func _say(text: String) -> void:
	_note = text
	_note_s = NOTE_S
	_wait = 0.0
