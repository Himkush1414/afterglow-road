class_name ThingGrid
extends Control
## A page of the book with drawings: the things of one chapter, each with its
## name, how many are carried and a mark when it can be made now. What can be
## made now stands first, what is not found out yet last and pale.

## The drawing of `thing` was pressed.
signal picked(thing: BookThing)

const COLUMNS := 4
const ROWS := 5
const PER_PAGE := COLUMNS * ROWS
const CELL := Vector2(186.0, 194.0)
const DRAWING_PX := 122.0
## What is not found out yet is drawn pale.
const UNKNOWN := Color(1.0, 1.0, 1.0, 0.42)

var things: Array[BookThing] = []
var maker: Maker
var bag: Inventory
var page := 0
var chosen: BookThing
## Buttons of this page, in the order of `things`.
var cells: Array[Button] = []

var _title: Label
var _grid := GridContainer.new()
var _foot: Label


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var area := Paper.area(self)
	_title = Paper.label(area, "", Paper.TITLE_PX)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Paper.rule(area)
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override(&"h_separation", 10)
	_grid.add_theme_constant_override(&"v_separation", 8)
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_child(_grid)
	_foot = Paper.label(area, "", Paper.SMALL_PX, Paper.SOFT)
	_foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Shows `list` under `heading`, from its first page.
func show_things(heading: String, list: Array[BookThing]) -> void:
	_title.text = heading
	things = order(list)
	page = 0
	refresh()


## What can be made now first, then what is known, then the rest; in each part
## as in the content.
func order(list: Array[BookThing]) -> Array[BookThing]:
	var parts: Array = [[], [], []]
	for t in list:
		if not t.known(maker.crafting):
			parts[2].append(t)
		elif can_make(t):
			parts[0].append(t)
		else:
			parts[1].append(t)
	var out: Array[BookThing] = []
	for part: Array in parts:
		out.append_array(part)
	return out


func can_make(t: BookThing) -> bool:
	return t.recipes.any(func(r: RecipeDef) -> bool: return maker.hindrance(r) == "")


func pages() -> int:
	return maxi(1, ceili(float(things.size()) / PER_PAGE))


func refresh() -> void:
	for b in cells:
		_grid.remove_child(b)
		b.queue_free()
	cells.clear()
	for t: BookThing in things.slice(page * PER_PAGE, (page + 1) * PER_PAGE):
		cells.append(_cell(t))
	_foot.text = "%d / %d" % [page + 1, pages()] if pages() > 1 else ""


func _cell(t: BookThing) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CELL
	if t == chosen:
		b.add_theme_stylebox_override(&"normal", Paper.box(Paper.EMBER, Color(Paper.EMBER, 0.12)))
	b.pressed.connect(func() -> void: picked.emit(t))
	_grid.add_child(b)
	var known := t.known(maker.crafting)
	var drawing := Paper.picture(b, t.picture(), DRAWING_PX)
	drawing.position = Vector2((CELL.x - DRAWING_PX) * 0.5, 8.0)
	drawing.size = Vector2(DRAWING_PX, DRAWING_PX)
	if not known:
		drawing.modulate = UNKNOWN
	var name := Paper.text(b, t.title(), 20, Paper.INK if known else Paper.SOFT)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name.position = Vector2(4.0, DRAWING_PX + 8.0)
	name.size = Vector2(CELL.x - 8.0, CELL.y - DRAWING_PX - 12.0)
	name.max_lines_visible = 2
	name.add_theme_constant_override(&"line_spacing", -4)
	var have := bag.count_of(t.id) if t.item != null and bag != null else 0
	if have > 0:
		var n := Paper.label(b, tr("fmt.count").format({"n": have}), 22, Paper.INK)
		n.position = Vector2(10.0, 4.0)
	if known and can_make(t):
		var mark := Paper.label(b, "●", 24, Paper.GREEN)
		mark.position = Vector2(CELL.x - 28.0, 0.0)
	return b
