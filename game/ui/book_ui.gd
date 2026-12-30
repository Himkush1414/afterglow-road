class_name BookUi
extends Control
## The one book of the player: a 3-D book with bending pages over the paused
## game, and on its pages everything that is carried, can be made, built and
## used. The two open pages are live: they are drawn from real controls, and
## the pointer is carried onto the bent paper. Ribbons at the side lead to the
## chapters: the bag, the things by what they are for, the notes, and how the
## player is. The bag key opens the bag, the build key the building pieces, the
## journal key the chapter that was open last; each closes it again, and so
## does a click beside the book. The pages are only drawn while it is open.

const KIND := &"book"
const PAPER := Color(0.93, 0.88, 0.76)
const LEATHER := Color(0.23, 0.12, 0.07)
const DIM := Color(0.0, 0.0, 0.0, 0.55)
const PAGE := Vector2(1.0, 1.4)
const COVER := Vector3(1.05, 0.03, 1.5)
## Sheets drawn under the open page on each side, and their spacing.
const UNDER := 6
const SHEET := 0.012
const OPEN_S := 0.45
const TURN_S := 0.38
const VITALS: Array[String] = ["health", "stamina", "hunger", "thirst", "warmth", "rest"]
const CHAPTERS: Array[StringName] = [
	&"bag",
	&"tools",
	&"hunt",
	&"fire",
	&"food",
	&"wear",
	&"camp",
	&"home",
	&"stuff",
	&"notes",
	&"me"
]
const RIBBON := Vector2(178.0, 58.0)
## Pointer events beside a page are sent there once, to end hovering.
const NOWHERE := Vector2(-50.0, -50.0)

var bag := InventoryUi.new()
var grid := ThingGrid.new()
var page := ThingPage.new()
var maker := Maker.new()
var chapter := &"bag"
## The work place whose things are shown instead of a chapter, or "".
var station := &""
## Everything the book tells about, and by id.
var things: Array[BookThing] = []
## Chapter -> its ribbon.
var ribbons := {}
## The pictures found on old stones (see BookPictures.pages).
var records: Callable = func() -> Array: return []
## Printed pages (notes, how the player is) and the first one shown.
var prints: Array[BookText] = []
var at_print := 0
## Uses the stack in a slot: Callable(slot) -> whether something happened.
var use_slot: Callable = func(_slot: int) -> bool: return false
## Beside the book: turn back, turn on, the thing shown before, shut.
var back_button: Button
var on_button: Button
var before_button: Button
var shut_button: Button

var _read: Callable
var _light := false
var _by := {}
var _before: Array[StringName] = []
var _note := ""
var _stale := false
var _view: SubViewport
var _cam: Camera3D
## Left and right page: the pictures of the controls on them.
var _desks: Array[SubViewport] = []
var _hover := -1
var _pressed_on := -1
var _pad_side := 0
var _left: Node3D
var _right: Node3D
var _left_page: BookPage
var _right_page: BookPage
var _turning: BookPage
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
	for side in 2:
		_desks.append(_desk(side == 0))
	_desks[0].add_child(bag)
	_desks[0].add_child(grid)
	_desks[1].add_child(page)
	page.maker = maker
	page.bag = bag
	grid.maker = maker
	_add_ribbons()
	_add_corner()
	bag.selection_changed.connect(_on_selected)
	bag.worn_selected.connect(_on_worn)
	grid.picked.connect(func(t: BookThing) -> void: tell(t.id))
	page.wanted.connect(tell)
	page.use_wanted.connect(_on_use)
	bag.use_wanted.connect(_use_slot)
	maker.made.connect(_on_made)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## `read` returns what the last chapter shows: {"heading", "vitals": {name:
## 0..1}, "lines": plain lines}. `light` makes the cheaper book for phones.
func setup(read: Callable, light: bool) -> void:
	_read = read
	_light = light


## Tells about what `c` knows from now on; `now` gives the game minute.
func follow(c: Crafting, now: Callable) -> void:
	maker.crafting = c
	maker.clock_now = now
	bag.clock_now = now
	grid.bag = bag.inventory
	things = BookThing.all(c)
	_by.clear()
	for t in things:
		if not _by.has(t.id):
			_by[t.id] = t
	for what: Signal in [bag.inventory.changed, bag.equipment.changed]:
		if not what.is_connected(_on_changed):
			what.connect(_on_changed)


## What the last chapter tells about `player` at the time of `clock`.
static func facts(player: Player, clock: GameClock) -> Dictionary:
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
		"heading": String(TranslationServer.translate("book.chapter.me")),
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
	}


## Opens the book at chapter `at` ("": where it was last).
func open(at := &"") -> void:
	if visible or not UiState.playing() or maker.crafting == null:
		return
	if _view == null:
		_build_book()
	maker.crafting.look_through()  # what is carried teaches too
	station = &""
	_before.clear()
	_show_chapter(chapter if at == &"" else at)
	_open_up()


## Opens the book at what is made at the work place `id`.
func open_station(id: StringName) -> void:
	open(&"tools")
	if visible:
		station = id
		_show_chapter(&"")


func close() -> void:
	if not visible:
		return
	hide()
	if _tween != null:
		_tween.kill()
	_turning.hide()
	maker.stop()
	bag.let_go()
	for v: SubViewport in _desks + [_view]:
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if chapter == &"":
		chapter = &"bag"
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


func _open_up() -> void:
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true
	for v: SubViewport in _desks + [_view]:
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_live()
	_fresh_tween().tween_method(_open_at, 0.0, 1.0, OPEN_S).set_trans(Tween.TRANS_SINE)
	if InputRouter.device == InputRouter.Device.GAMEPAD:
		_focus_on(0)


## Goes to chapter `to`, turning the pages that way.
func go(to: StringName) -> void:
	if to == chapter and station == &"":
		return
	var step := 1 if CHAPTERS.find(to) >= CHAPTERS.find(chapter) else -1
	_before.clear()
	_leaf(
		step,
		func() -> void:
			station = &""
			_show_chapter(to)
	)


## Turns one sheet, `step` 1 forward or -1 back: within the chapter, else to
## the next one. False when there is none.
func turn(step: int) -> bool:
	if _tween != null and _tween.is_running():
		return false
	if _printed():
		var to := at_print + 2 * step
		if to >= 0 and to < prints.size():
			_leaf(step, _show_prints.bind(to))
			return true
	elif grid.visible and grid.page + step >= 0 and grid.page + step < grid.pages():
		_leaf(
			step,
			func() -> void:
				grid.page += step
				grid.refresh()
		)
		return true
	var next := CHAPTERS.find(chapter) + step
	if chapter == &"" or next < 0 or next >= CHAPTERS.size():
		return false
	go(CHAPTERS[next])
	return true


## Tells about the item or piece `id` on the right page.
func tell(id: StringName) -> void:
	var t: BookThing = _by.get(id)
	if t == null:
		return
	if page.thing != null and page.thing != t:
		_before.append(page.thing.id)
	maker.stop()
	_note = ""
	bag.select(-1)
	grid.chosen = t
	page.show_thing(t)
	for r in t.recipes:
		maker.crafting.looked_at(r.id)
	if grid.visible:
		grid.refresh()


## Back to the thing told about before; false when there was none.
func tell_before() -> bool:
	if _before.is_empty():
		return false
	tell(_before.pop_back())
	_before.pop_back()  # what `tell` has just remembered
	return true


func _printed() -> bool:
	return chapter in [&"notes", &"me"]


func _show_chapter(to: StringName) -> void:
	chapter = to
	for id: StringName in ribbons:
		_paint_ribbon(ribbons[id], id == to)
	bag.visible = to == &"bag"
	grid.visible = not bag.visible and not _printed()
	page.visible = not _printed()
	maker.stop()
	_note = ""
	_clear_prints()
	if _printed():
		_print()
		_show_prints(0)
		return
	if bag.visible:
		bag.refresh()
		var first := -1
		for i in bag.inventory.slots.size():
			if first < 0 and bag.inventory.slots[i] != null:
				first = i
		page.show_thing(null)
		bag.select(-1)
		bag.select(first)
		bag.refresh()
		return
	var list: Array[BookThing] = []
	var heading := tr("book.chapter." + String(to))
	if to == &"":
		heading = tr("craft.at").format({"station": tr("piece." + String(station))})
		list = things.filter(_made_here)
	else:
		list = things.filter(func(t: BookThing) -> bool: return t.chapter() == to)
	grid.show_things(heading, list)
	page.show_thing(grid.things[0] if not grid.things.is_empty() else null)
	grid.chosen = page.thing
	grid.refresh()


func _made_here(t: BookThing) -> bool:
	return t.recipes.any(func(r: RecipeDef) -> bool: return r.station == station)


## The pages of the notes, or of how the player is.
func _print() -> void:
	if chapter == &"notes":
		prints.append_array(BookPictures.pages(records.call(), 1))
		for g in BookRecipes.guide():
			var note := BookText.new(g.title, [], prints.size() + 1)
			note.text = g.text
			prints.append(note)
		var unknown := maker.crafting.all().size() - maker.crafting.known.size()
		if unknown > 0:
			var more := BookText.new(tr("book.more"), [], prints.size() + 1)
			more.text = tr("book.unknown").format({"n": unknown})
			prints.append(more)
	elif _read.is_valid():
		prints.append(vitals_page(_read.call()))
	for i in prints.size():
		_desks[i % 2].add_child(prints[i])


static func vitals_page(data: Dictionary) -> BookText:
	var body: Array[Dictionary] = []
	for key: String in data.vitals:
		var name := String(TranslationServer.translate("vital." + key))
		body.append({"name": name, "share": float(data.vitals[key])})
	for line: String in data.lines:
		body.append({"name": line})
	return BookText.new(String(data.heading), body, 1)


func _show_prints(first: int) -> void:
	at_print = first
	for i in prints.size():
		prints[i].visible = i / 2 == first / 2


func _clear_prints() -> void:
	for p in prints:
		p.get_parent().remove_child(p)
		p.queue_free()
	prints.clear()


func _on_selected(at: int) -> void:
	if at < 0 or not bag.visible:
		return
	_before.clear()
	_note = ""
	page.show_thing(_by.get(bag.inventory.slots[at].def.id), at)


func _on_worn(at: StringName) -> void:
	_before.clear()
	_note = ""
	page.show_thing(_by.get((bag.equipment.worn[at] as ItemStack).def.id))


func _on_changed() -> void:
	_stale = true


## The bag changed: the numbers and buttons follow.
func _freshen() -> void:
	_stale = false
	if _printed():
		return
	if grid.visible:
		grid.refresh()
	page.refresh()
	page.say(_note)


func _process(delta: float) -> void:
	if not visible:
		return
	maker.advance(delta)
	before_button.visible = not _before.is_empty()
	if _stale:
		_freshen()


func _on_made(r: RecipeDef, left: Array[ItemStack]) -> void:
	var def: ItemDef = maker.item_of.call(r.output)
	var key := "book.made" if left.is_empty() else "book.made_ground"
	_note = tr(key).format({"n": r.qty, "item": tr(def.name_key) if def != null else ""})
	_stale = true


## Uses `t`: in the bag, or in the hands with the book shut.
## Uses the stack in slot `at` of the bag at once (a double click).
func _use_slot(at: int) -> void:
	var t: BookThing = _by.get(bag.inventory.slots[at].def.id)
	page.show_thing(t, at)
	_on_use(t, at)


func _on_use(t: BookThing, slot: int) -> void:
	if slot < 0 and maker.crafting.free and not t.recipes.is_empty():
		maker.crafting.make(t.recipes[0], maker.item_of, maker.clock_now.call())
		page.slot = page.first_slot()
		slot = page.slot
	var why := page.use_reason()
	if slot < 0 or why != "":
		_note = why  # stays when the page is drawn again
		page.say(why)
		return
	if ItemUse.in_the_bag(bag.inventory.slots[slot]):
		var name := t.title()
		if use_slot.call(slot):
			_note = tr("book.used." + String(ItemUse.kind(t.item))).format({"item": name})
		_stale = true
		return
	close()
	use_slot.call(slot)


func _on_intent(name: StringName, kind: StringName) -> void:
	var at: Variant = {&"inventory": &"bag", &"build": &"home", &"journal": &""}.get(name)
	var pressed := kind == (&"tap" if name == &"journal" else &"press")
	if not pressed:
		return
	if visible and UiState.panel == KIND:
		if name == &"back" and bag.split_box.visible:
			bag.split_box.cancel()
		elif name == &"back" or at != null:
			close()
	elif at != null:
		open(at)


# --- the pointer on the paper


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null or _view == null or (_tween != null and _tween.is_running()):
		return
	accept_event()
	var hit := spot(mouse.position)
	var side: int = hit[0]
	var click := event as InputEventMouseButton
	if click != null and click.pressed:
		_pressed_on = side
		if side < 0:
			if click.button_index == MOUSE_BUTTON_LEFT:
				close()
			return
	if _pressed_on >= 0:
		side = _pressed_on  # a drag stays with the page it began on
	if _hover >= 0 and _hover != side:
		var away := InputEventMouseMotion.new()
		away.position = NOWHERE
		away.global_position = NOWHERE
		_desks[_hover].push_input(away, true)
	_hover = side
	if side >= 0:
		var there := mouse.duplicate() as InputEventMouse
		there.position = hit[1] if hit[0] == side else NOWHERE
		there.global_position = there.position
		_desks[side].push_input(there, true)
	if click != null and not click.pressed:
		_pressed_on = -1


## [page (0 left, 1 right, -1 beside the book), place on that page in its own
## pixels] under the point `at` of this control.
func spot(at: Vector2) -> Array:
	var in_view := at * Vector2(_view.size) / size.max(Vector2.ONE)
	var from := _cam.project_ray_origin(in_view)
	var way := _cam.project_ray_normal(in_view)
	for side in 2:
		var sheet: BookPage = [_left_page, _right_page][side]
		var into := sheet.global_transform.affine_inverse()
		var uv: Variant = sheet.hit(into * from, into.basis * way)
		if uv != null:
			return [side, (uv as Vector2) * BookText.SIZE]
	return [-1, Vector2.ZERO]


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed():
		return
	if event is InputEventJoypadButton:
		_pad(event)
		return
	for step: Array in [[&"ui_right", 1], [&"ui_left", -1]]:
		if event.is_action_pressed(step[0]):
			turn(step[1])
			get_viewport().set_input_as_handled()
	if event.is_action_pressed(&"ui_text_backspace"):
		tell_before()
		get_viewport().set_input_as_handled()


## A gamepad walks over the buttons of a page and from page to page; the
## shoulder buttons turn the pages.
func _pad(event: InputEventJoypadButton) -> void:
	get_viewport().set_input_as_handled()
	if event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		turn(1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1)
		return
	var desk := _desks[_pad_side]
	var before := desk.gui_get_focus_owner()
	if before == null:
		_focus_on(_pad_side)
		return
	desk.push_input(event, true)
	var side := -1
	if event.is_action_pressed(&"ui_right"):
		side = 1
	elif event.is_action_pressed(&"ui_left"):
		side = 0
	if side >= 0 and side != _pad_side and desk.gui_get_focus_owner() == before:
		_focus_on(side)


func _focus_on(side: int) -> void:
	_pad_side = side
	for b: Button in _desks[side].find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			b.grab_focus()
			return


# --- the book itself


func _add_ribbons() -> void:
	var column := Paper.column(self, 8)
	column.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	column.grow_vertical = Control.GROW_DIRECTION_BOTH
	column.offset_left = 18.0
	for id in CHAPTERS:
		var b := Button.new()
		b.text = "book.chapter." + String(id)
		b.custom_minimum_size = RIBBON
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_override(&"font", Paper.theme().default_font)
		b.add_theme_font_size_override(&"font_size", 24)
		b.pressed.connect(go.bind(id))
		column.add_child(b)
		ribbons[id] = b


## Buttons for turning, going back and closing, right of the book.
func _add_corner() -> void:
	var column := Paper.column(self, 8)
	column.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.grow_vertical = Control.GROW_DIRECTION_BOTH
	column.offset_right = -18.0
	shut_button = _side_button(column, "common.close", close)
	before_button = _side_button(column, "book.back", tell_before)
	var row := Paper.row(column, 8)
	back_button = _side_button(row, "◀", turn.bind(-1))
	on_button = _side_button(row, "▶", turn.bind(1))


func _side_button(on: Node, words: String, todo: Callable) -> Button:
	var b := Button.new()
	b.text = words
	b.custom_minimum_size = Vector2(RIBBON.x * 0.5 - 4.0, RIBBON.y)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override(&"font", Paper.theme().default_font)
	b.add_theme_font_size_override(&"font_size", 24)
	b.pressed.connect(func() -> void: todo.call())
	_paint_ribbon(b, false)
	on.add_child(b)
	return b


func _paint_ribbon(b: Button, chosen: bool) -> void:
	var cloth := Color(0.62, 0.2, 0.12) if chosen else Color(0.3, 0.17, 0.1, 0.94)
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		var lit := cloth.lightened(0.12) if state == &"hover" else cloth
		b.add_theme_stylebox_override(state, Paper.box(Color(0.9, 0.78, 0.55, 0.55), lit))


## One side of the open book as a small screen of its own.
func _desk(left: bool) -> SubViewport:
	var v := SubViewport.new()
	v.disable_3d = true
	v.size = Vector2i(BookText.SIZE)
	v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	v.gui_embed_subwindows = true
	var sheet := BookText.new("", [], 0)
	sheet.left_page = left
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sheet)
	add_child(v)
	for c: Control in [bag, grid] if left else [page]:
		c.theme = Paper.theme()
	return v


## The open pages show what is on them now.
func _live() -> void:
	_turning.hide()
	_left_page.set_picture(1, _desks[0].get_texture())
	_right_page.set_picture(0, _desks[1].get_texture())


## Turns a sheet over while `change` puts new things on the pages.
func _leaf(step: int, change: Callable) -> void:
	if _tween != null and _tween.is_running():
		_tween.custom_step(OPEN_S + TURN_S)
	var old: Array[Texture2D] = [_photo(0), _photo(1)]
	change.call()
	_live()
	if step > 0:
		_turning.set_picture(0, old[1])
		_turning.set_picture(1, _desks[0].get_texture())
		_left_page.set_picture(1, old[0])
	else:
		_turning.set_picture(0, _desks[1].get_texture())
		_turning.set_picture(1, old[0])
		_right_page.set_picture(0, old[1])
	var from := 0.0 if step > 0 else 1.0
	_turning.turn = from
	_turning.show()
	var tween := _fresh_tween()
	tween.tween_property(_turning, "turn", 1.0 - from, TURN_S)
	tween.tween_callback(_live)


## What a page looks like now, as a picture that stays.
func _photo(side: int) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null  # nothing is drawn
	var image := _desks[side].get_texture().get_image()
	return ImageTexture.create_from_image(image) if image != null else null


func _fresh_tween() -> Tween:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	return _tween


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
	move_child(box, 1)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_DISABLED if _light else Viewport.MSAA_4X
	box.add_child(_view)
	var cam := Camera3D.new()
	cam.fov = 32.0
	cam.position = Vector3(0.0, 2.62, 0.62)
	_view.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0.0, 0.06, 0.0))
	_cam = cam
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
