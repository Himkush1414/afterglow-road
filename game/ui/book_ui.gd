class_name BookUi
extends Control
## The journal as a real book: a 3-D book with bending pages, seen from above
## over the paused game. The journal key opens and closes it. The first page
## shows the vitals, the next ones every kind of item in the bag with its
## count. Left and right (or a click on that half) turn the page; a click
## beside the book closes it. It has its own small 3-D world, which is drawn
## only while the book is open; on phones with smaller pages, fewer bends and
## no shadows.

const KIND := &"book"
const PAPER := Color(0.93, 0.88, 0.76)
const LEATHER := Color(0.23, 0.12, 0.07)
const DIM := Color(0.0, 0.0, 0.0, 0.55)
const PAGE := Vector2(1.0, 1.4)
const COVER := Vector3(1.05, 0.03, 1.5)
## Sheets drawn under the open page on each side, and their spacing.
const UNDER := 6
const SHEET := 0.012
const OPEN_S := 0.7
const TURN_S := 0.6
const VITALS: Array[String] = ["health", "stamina", "hunger", "thirst", "warmth", "rest"]

## The spread shown: pages 2 × spread and 2 × spread + 1.
var spread := 0
## Page contents, made when the book opens.
var pages: Array[BookText] = []
## Page indices where a new heading begins.
var starts: Array[int] = []

var _read: Callable
var _light := false
var _view: SubViewport
var _left: Node3D
var _right: Node3D
var _left_page: BookPage
var _right_page: BookPage
var _turning: BookPage
var _prints: Array[SubViewport] = []
var _tween: Tween


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## `read` returns what the book shows: {"heading", "vitals": {name: 0..1},
## "lines": plain lines, "items": Array of ItemStack or null}. `light` makes
## the cheaper book for phones.
func setup(read: Callable, light: bool) -> void:
	_read = read
	_light = light


## What the book tells about `player` at the time of `clock`.
static func facts(player: Player, clock: GameClock, known: Crafting = null) -> Dictionary:
	var top := float(ContentDB.tuning("vitals").max)
	var shares := {"stamina": player.stamina.value / maxf(player.stamina.max_value, 0.01)}
	for key in VITALS:
		if not shares.has(key):
			shares[key] = float(player.vitals.get(key)) / top
	var hours := clock.clock_hours()
	var time := {"hh": "%02d" % int(hours), "mm": "%02d" % int(fmod(hours * 60.0, 60.0))}
	var clock_text := TranslationServer.translate("fmt.clock").format(time)
	var bag := player.inventory
	var carried := {"kg": "%.1f" % bag.weight_kg(), "cap": "%.1f" % bag.capacity_kg}
	return {
		"heading": String(TranslationServer.translate("journal.title")),
		"vitals": shares,
		"lines":
		[
			TranslationServer.translate("fmt.day_clock").format(
				{"day": clock.day(), "clock": clock_text}
			),
			(
				"%s  %s"
				% [
					TranslationServer.translate("inv.load"),
					TranslationServer.translate("inv.load_value").format(carried)
				]
			),
		],
		"items": bag.slots,
		"crafting": known,
	}


func open() -> void:
	if visible or not UiState.playing() or not _read.is_valid():
		return
	if _view == null:
		_build_book()
	_print_pages(_read.call())
	spread = 0
	_show_spread()
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_fresh_tween().tween_method(_open_at, 0.0, 1.0, OPEN_S).set_trans(Tween.TRANS_SINE)


func close() -> void:
	if not visible:
		return
	hide()
	if _tween != null:
		_tween.kill()
	_turning.hide()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


## Turns one sheet, `step` 1 forward or -1 back; false when there is none.
func turn(step: int) -> bool:
	var to := spread + step
	if to < 0 or to * 2 >= pages.size() or (_tween != null and _tween.is_running()):
		return false
	var low := mini(spread, to)
	_turning.set_picture(0, _picture(low * 2 + 1))
	_turning.set_picture(1, _picture(low * 2 + 2))
	_turning.show()
	_left_page.set_picture(1, _picture(low * 2))
	_right_page.set_picture(0, _picture(low * 2 + 3))
	spread = to
	var from := 0.0 if step > 0 else 1.0
	_turning.turn = from
	var tween := _fresh_tween()
	tween.tween_property(_turning, "turn", 1.0 - from, TURN_S)
	tween.tween_callback(_show_spread)
	return true


## The contents as pages: vitals and lines first, then the items, one row
## per kind with its total count, BookText.ROWS to a page.
static func contents(data: Dictionary) -> Array[BookText]:
	var out: Array[BookText] = []
	var body: Array[Dictionary] = []
	var vitals: Dictionary = data.vitals
	for key: String in VITALS:
		if vitals.has(key):
			var label := String(TranslationServer.translate("vital." + key))
			body.append({"name": label, "share": float(vitals[key])})
	body.append({"name": ""})
	for line: String in data.lines:
		body.append({"name": line})
	out.append(BookText.new(data.heading, body, 1))
	var counts := {}
	for s: ItemStack in data.items:
		if s != null:
			counts[s.def.name_key] = int(counts.get(s.def.name_key, 0)) + s.n
	var rows: Array[Dictionary] = []
	for key: String in counts:
		rows.append({"name": String(TranslationServer.translate(key)), "count": counts[key]})
	if rows.is_empty():
		rows.append({"name": String(TranslationServer.translate("journal.empty"))})
	var title := String(TranslationServer.translate("inv.tab.bag"))
	for i in range(0, rows.size(), BookText.ROWS):
		out.append(BookText.new(title, rows.slice(i, i + BookText.ROWS), out.size() + 1))
	if data.get("crafting") is Crafting:
		_add_knowledge(out, data.crafting)
	return out


## Advice and recipes, each chapter on a page of its own.
static func _add_knowledge(out: Array[BookText], c: Crafting) -> void:
	for g in BookRecipes.guide():
		var page := BookText.new(g.title, [], out.size() + 1)
		page.text = g.text
		out.append(page)
	for chapter in BookRecipes.chapters(c):
		var rows: Array[Dictionary] = chapter.rows
		for i in range(0, rows.size(), BookText.ROWS):
			var part := rows.slice(i, i + BookText.ROWS)
			out.append(BookText.new(chapter.title, part, out.size() + 1))
	var hidden := BookRecipes.unknown(c)
	if hidden > 0 and not out.is_empty():
		var line := String(TranslationServer.translate("book.unknown")).format({"n": hidden})
		var page := BookText.new(
			String(TranslationServer.translate("book.more")), [], out.size() + 1
		)
		page.text = line
		out.append(page)


## Opens the book where the next (`step` 1) or the previous chapter begins.
func leaf_to(step: int) -> bool:
	if _tween != null and _tween.is_running():
		return false
	var to := -1
	for page in starts:
		var at := page / 2
		if step > 0 and at > spread:
			to = at
			break
		if step < 0 and at < spread:
			to = at
	if to < 0:
		return false
	spread = to
	_show_spread()
	return true


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var from_middle := (click.position.x - size.x * 0.5) / maxf(size.y, 1.0)
	if absf(from_middle) > 0.75:
		close()
	else:
		turn(1 if from_middle > 0.0 else -1)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	for step: Array in [[&"ui_right", 1], [&"ui_left", -1]]:
		if event.is_action_pressed(step[0]):
			turn(step[1])
			get_viewport().set_input_as_handled()
	for step: Array in [[&"ui_down", 1], [&"ui_up", -1]]:
		if event.is_action_pressed(step[0]):
			leaf_to(step[1])
			get_viewport().set_input_as_handled()


func _on_intent(name: StringName, kind: StringName) -> void:
	if name == &"journal" and kind == &"tap" and UiState.playing():
		open()
	elif visible and UiState.panel == KIND:
		if (name == &"journal" and kind == &"tap") or (name == &"back" and kind == &"press"):
			close()


func _fresh_tween() -> Tween:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	return _tween


## Prints every page once into its own picture.
func _print_pages(data: Dictionary) -> void:
	for p in _prints:
		p.queue_free()
	_prints.clear()
	pages = contents(data)
	starts.clear()
	for i in pages.size():
		if i == 0 or pages[i].heading != pages[i - 1].heading:
			starts.append(i)
	var scale_to := 0.6 if _light else 1.0
	for page in pages:
		var v := SubViewport.new()
		v.disable_3d = true
		v.size = Vector2i(BookText.SIZE * scale_to)
		v.size_2d_override = Vector2i(BookText.SIZE)
		v.size_2d_override_stretch = true
		v.render_target_update_mode = SubViewport.UPDATE_ONCE
		v.add_child(page)
		add_child(v)
		_prints.append(v)


func _picture(page: int) -> Texture2D:
	return _prints[page].get_texture() if page < _prints.size() else null


func _show_spread() -> void:
	_turning.hide()
	_left_page.set_picture(1, _picture(spread * 2))
	_right_page.set_picture(0, _picture(spread * 2 + 1))


## The book's left half lies on the right one at 0 and is folded open at 1.
func _open_at(k: float) -> void:
	_left.rotation.z = -PI * 0.92 * (1.0 - k)
	modulate.a = clampf(k * 4.0, 0.0, 1.0)


func _build_book() -> void:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_DISABLED if _light else Viewport.MSAA_4X
	box.add_child(_view)
	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.position = Vector3(0.0, 2.35, 1.15)
	_view.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0.0, 0.0, 0.04))
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.93, 0.84)
	env.ambient_light_energy = 0.6
	cam.environment = env
	var lamp := DirectionalLight3D.new()
	lamp.light_color = Color(1.0, 0.93, 0.82)
	lamp.light_energy = 0.62
	lamp.shadow_enabled = not _light
	lamp.directional_shadow_max_distance = 6.0
	_view.add_child(lamp)
	lamp.look_at_from_position(Vector3(-1.6, 1.7, -0.9), Vector3.ZERO)
	_left = _half(-1.0)
	_right = _half(1.0)
	_left_page = _left.get_child(-1)
	_right_page = _right.get_child(-1)
	_turning = _sheet(UNDER, 0.0)
	_view.add_child(_turning)
	_turning.hide()


## One side of the book: its cover, the sheets under the open page and, as
## the last child, the open page. `side` -1 left, 1 right.
func _half(side: float) -> Node3D:
	var half := Node3D.new()
	_view.add_child(half)
	var cover := MeshInstance3D.new()
	var board := BoxMesh.new()
	board.size = COVER
	cover.mesh = board
	var leather := StandardMaterial3D.new()
	leather.albedo_color = LEATHER
	leather.roughness = 0.6
	cover.material_override = leather
	cover.position = Vector3(side * COVER.x * 0.5, -COVER.y * 0.5 - SHEET, 0.0)
	half.add_child(cover)
	for i in UNDER:
		half.add_child(_sheet(i, 0.0 if side > 0.0 else 1.0))
	return half


func _sheet(level: int, at: float) -> BookPage:
	var page := BookPage.new()
	page.base = level * SHEET
	# The sheets below stick out a little, as in a real block of pages.
	var w := PAGE.x + (UNDER - 1 - mini(level, UNDER - 1)) * SHEET * 0.5
	page.setup(w, PAGE.y, 12 if _light else 28, null, null)
	page.turn = at
	return page
