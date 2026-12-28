class_name CraftColumn
extends VBoxContainer
## The bag panel's list of things to make (15 §3): one row per known recipe
## of the station with the icon and name of what it makes, what each input
## has and needs (missing ones in red; a tap goes to the next option), the
## tool it needs, and a button to hold for the recipe's time. Holding on
## makes the next one while there is enough. Letting go loses nothing.

## `recipe` was made; `left` found no room in the inventory.
signal made(recipe: RecipeDef, left: Array[ItemStack])
## `recipe` sets up a piece and can be paid: its place is to be chosen.
signal place_wanted(recipe: RecipeDef)

const WIDTH := 392
const HEIGHT := 430
const ICON_PX := 48
const INPUT_PX := 26
const BUTTON := Vector2(92, 44)
const FONT_SIZE := 14
const SMALL := 12
const GAP_PX := 6
const MISSING := Color(0.93, 0.42, 0.36)
const FAINT := 0.45
const PIECE_ICONS := "assets/icons/pieces/piece_"

var crafting: Crafting
var station := &"hand"
var only_possible := false
## Recipe id -> {"row", "name", "dot", "inputs" (box), "tool", "make", "bar"}.
var rows := {}
var filter_buttons: Array[Button] = []
## Goes to the pieces of buildings and back.
var build_button := Button.new()
var list := VBoxContainer.new()
## The recipe being made (its button is held), or null, and for how long.
var making: RecipeDef = null
var held_s := 0.0
## Seconds a recipe takes are divided by this (a test or a rule may hurry).
var speed := 1.0
var item_of: Callable = func(id: StringName) -> ItemDef: return ContentDB.item(id)
var clock_now: Callable = func() -> float: return 0.0

var _style: StyleBox
var _on_style: StyleBox
var _title: Label


func _init(style: StyleBox, on_style: StyleBox) -> void:
	_style = style
	_on_style = on_style
	add_theme_constant_override(&"separation", GAP_PX)
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", GAP_PX)
	add_child(top)
	var title := _label("craft.tab.hand", FONT_SIZE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_title = title
	build_button.text = "build.title"
	build_button.add_theme_font_size_override(&"font_size", SMALL)
	build_button.pressed.connect(
		func() -> void: at(&"hand" if station == RecipeDef.BUILDING else RecipeDef.BUILDING)
	)
	top.add_child(build_button)
	for key: String in ["craft.filter.all", "craft.filter.can"]:
		var b := Button.new()
		b.text = key
		b.add_theme_font_size_override(&"font_size", SMALL)
		b.pressed.connect(show_only_possible.bind(key == "craft.filter.can"))
		top.add_child(b)
		filter_buttons.append(b)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(WIDTH, HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", GAP_PX)
	scroll.add_child(list)
	show_only_possible(false)


## Lists what `c` knows from now on.
func follow(c: Crafting) -> void:
	crafting = c
	refresh()


## Lists what is made at `id` (a build piece, or &"hand").
func at(id: StringName) -> void:
	station = id
	if id == &"hand":
		_title.text = "craft.tab.hand"
	elif id == RecipeDef.BUILDING:
		_title.text = "build.title"
	else:
		_title.text = tr("craft.at").format({"station": tr("piece." + String(id))})
	refresh()


func show_only_possible(on: bool) -> void:
	only_possible = on
	for i in filter_buttons.size():
		var chosen := (i == 1) == on
		_paint(filter_buttons[i], _on_style if chosen else _style)
	refresh()


## Brings every row up to date.
func refresh() -> void:
	if crafting == null:
		return
	crafting.look_through()  # what is carried teaches too
	var building := station == RecipeDef.BUILDING
	_paint(build_button, _on_style if building else _style)
	build_button.visible = (
		building or (station == &"hand" and not crafting.listed(RecipeDef.BUILDING).is_empty())
	)
	var known := crafting.listed(station)
	var ids := known.map(func(r: RecipeDef) -> StringName: return r.id)
	for id: StringName in rows.keys():
		if id not in ids:
			(rows[id].row as Control).queue_free()
			rows.erase(id)
	for r in known:
		if not rows.has(r.id):
			rows[r.id] = _build(r)
		_show(r, rows[r.id])


## The button of `r` went down: starts making it when that is possible.
func begin(r: RecipeDef) -> void:
	crafting.looked_at(r.id)
	held_s = 0.0
	making = r if crafting.can_make(r) else null
	if making != null and r.piece != &"":
		making = null
		place_wanted.emit(r)
		return
	refresh()


## Any button came up: what is not finished is not made, and nothing is lost.
func release() -> void:
	making = null
	held_s = 0.0
	refresh()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		advance(delta)
	elif making != null:
		release()


## Moves the thing being made on by `delta` seconds.
func advance(delta: float) -> void:
	if making == null:
		return
	held_s += delta * speed
	if held_s >= making.time:
		held_s = 0.0
		var r := making
		var left: Variant = crafting.make(r, item_of, clock_now.call())
		if left == null or not crafting.can_make(r):
			making = null
		if left != null:
			made.emit(r, left)
		refresh()
	elif rows.has(making.id):
		(rows[making.id].bar as ProgressBar).value = held_s / making.time


func _build(r: RecipeDef) -> Dictionary:
	var panel := PanelContainer.new()
	var frame := _style.duplicate() as StyleBox
	frame.set_content_margin_all(GAP_PX)
	panel.add_theme_stylebox_override(&"panel", frame)
	list.add_child(panel)
	var box := HBoxContainer.new()
	box.add_theme_constant_override(&"separation", GAP_PX)
	panel.add_child(box)
	var icon := _icon(ICON_PX)
	box.add_child(icon)
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override(&"separation", 2)
	box.add_child(middle)
	var head := HBoxContainer.new()
	middle.add_child(head)
	var title := _label("", FONT_SIZE)
	head.add_child(title)
	var dot := _label("craft.new", SMALL)
	dot.add_theme_color_override(&"font_color", InventoryUi.ACCENT)
	head.add_child(dot)
	var inputs := HFlowContainer.new()
	inputs.add_theme_constant_override(&"h_separation", GAP_PX)
	middle.add_child(inputs)
	for i in r.inputs.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, INPUT_PX + 4)
		b.add_theme_font_size_override(&"font_size", SMALL)
		b.add_theme_constant_override(&"icon_max_width", INPUT_PX)
		b.flat = (r.inputs[i] as Array).size() < 2
		b.pressed.connect(_next_option.bind(r, i))
		inputs.add_child(b)
	var tool := _label("", SMALL)
	middle.add_child(tool)
	var right := VBoxContainer.new()
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(right)
	var make := Button.new()
	make.text = "craft.make" if r.piece == &"" else "craft.place"
	make.tooltip_text = "craft.hold" if r.piece == &"" else ""
	make.custom_minimum_size = BUTTON
	make.add_theme_font_size_override(&"font_size", FONT_SIZE)
	make.button_down.connect(begin.bind(r))
	make.button_up.connect(release)
	right.add_child(make)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.custom_minimum_size = Vector2(BUTTON.x, 5)
	right.add_child(bar)
	return {
		"row": panel,
		"icon": icon,
		"name": title,
		"dot": dot,
		"inputs": inputs,
		"tool": tool,
		"make": make,
		"bar": bar
	}


func _show(r: RecipeDef, w: Dictionary) -> void:
	var out: ItemDef = item_of.call(r.output)
	(w.icon as TextureRect).texture = _picture(out) if out != null else _piece_picture(r)
	var title := tr(out.name_key) if out != null else tr(r.piece_name)
	(w.name as Label).text = title + (" ×%d" % r.qty if r.qty > 1 else "")
	(w.dot as Label).visible = crafting.is_new(r.id)
	var plan := crafting.plan(r)
	var used := {}
	for i in r.inputs.size():
		var o: Dictionary = (plan[0] as Array)[i]
		var have := maxi(0, crafting.count_for(r, o.item) - int(used.get(o.item, 0)))
		used[o.item] = int(used.get(o.item, 0)) + int(o.qty)
		var def: ItemDef = item_of.call(StringName(o.item))
		var b := (w.inputs as Control).get_child(i) as Button
		b.icon = _picture(def)
		b.text = "%d/%d" % [have, int(o.qty)]
		b.tooltip_text = tr(def.name_key if def != null else "item." + String(o.item))
		if b.icon == null:
			b.text = b.tooltip_text + " " + b.text
		var colour := InventoryUi.TEXT if have >= int(o.qty) or crafting.free else MISSING
		for state: StringName in [&"font_color", &"font_hover_color", &"font_focus_color"]:
			b.add_theme_color_override(state, colour)
	var tool := w.tool as Label
	tool.visible = not crafting.has_tool(r)
	if tool.visible:
		var names := r.tool_classes.map(func(c: StringName) -> String: return tr("tool." + c))
		tool.text = tr("craft.needs_tool").format({"tool": " / ".join(names)})
		tool.add_theme_color_override(&"font_color", MISSING)
	var can := crafting.can_make(r)
	(w.make as Button).disabled = not can
	(w.icon as Control).modulate.a = 1.0 if can else FAINT
	(w.bar as ProgressBar).value = held_s / r.time if making == r else 0.0
	(w.row as Control).visible = can or not only_possible


func _next_option(r: RecipeDef, i: int) -> void:
	crafting.looked_at(r.id)
	crafting.cycle(r, i)
	refresh()


func _paint(b: Button, style: StyleBox) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		b.add_theme_stylebox_override(state, style)


static func _picture(def: ItemDef) -> Texture2D:
	if def == null or def.icon == "" or not ResourceLoader.exists(def.icon):
		return null
	return load(def.icon) as Texture2D


## A piece shows its own picture, or that of the first thing it costs.
func _piece_picture(r: RecipeDef) -> Texture2D:
	var path := "%s/%s%s.png" % [ContentDB.root, PIECE_ICONS, r.piece]
	if r.piece != &"" and ResourceLoader.exists(path):
		return load(path) as Texture2D
	if r.inputs.is_empty():
		return null
	return _picture(item_of.call(StringName(str(r.inputs[0][0].item))))


static func _icon(px: int) -> TextureRect:
	var t := TextureRect.new()
	t.custom_minimum_size = Vector2(px, px)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return t


static func _label(key: String, px: int) -> Label:
	var l := Label.new()
	l.text = key
	l.add_theme_font_size_override(&"font_size", px)
	l.add_theme_color_override(&"font_color", InventoryUi.TEXT)
	return l
