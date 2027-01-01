class_name ThingPage
extends Control
## The page of the book about one thing: a large drawing, what it is for, what
## it takes (pressing a material goes to its page), how it is used step by
## step, and buttons to make and to use it. The buttons are always there: when
## one is of no use now it looks faded, and pressing it says why.

## Go to the page of the item or piece `id`.
signal wanted(id: StringName)
## Use what is in slot `slot` of the bag (-1: there is none yet).
signal use_wanted(thing: BookThing, slot: int)

const DRAWING_PX := 330.0
const NEED_PX := 58.0
const SMALL_DRAWING_PX := 64.0
const MOST_GOOD_FOR := 9
## Bag actions offered beside "use", in ItemActions' order.
const SIDE_ACTIONS: Array[StringName] = [&"sharpen", &"split", &"drop", &"empty"]
const MANY := 5

var maker: Maker
var bag: InventoryUi
var thing: BookThing
## The slot of the bag this page is about, or -1.
var slot := -1
## Why the stack in a slot cannot be used: Callable(slot) -> text key or "".
var use_hindrance: Callable = func(_slot: int) -> String: return ""
## By name: "make", "many", "use", the side actions, "unequip".
var buttons := {}
var bar: ProgressBar
var said: Label
var area: VBoxContainer


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows `t`; `at` is the slot of the bag it was picked from, or -1.
func show_thing(t: BookThing, at := -1) -> void:
	thing = t
	slot = at
	refresh()


## Says `words` at the foot of the page.
func say(words: String) -> void:
	if said != null:
		said.text = words


func refresh() -> void:
	if area != null:
		remove_child(area)
		area.queue_free()
	area = Paper.area(self)
	buttons.clear()
	bar = null
	said = null
	if thing == null:
		return
	if slot >= 0 and (slot >= bag.inventory.slots.size() or bag.inventory.slots[slot] == null):
		slot = -1
	if slot < 0 and thing.item != null:
		slot = first_slot()
	var known := thing.known(maker.crafting)
	_head(known)
	var r := thing.best(maker)
	_facts()
	if not known:
		_hint(r)
	_needs(r)
	_how()
	_good_for()
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(gap)
	said = Paper.text(area, "", Paper.SMALL_PX, Paper.RED)
	said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_make_row(r)
	_use_row()


## The first slot of the bag that holds the thing, or -1.
func first_slot() -> int:
	for i in bag.inventory.slots.size():
		var s: ItemStack = bag.inventory.slots[i]
		if s != null and s.def.id == thing.id:
			return i
	return -1


func _head(known: bool) -> void:
	var title := Paper.label(area, thing.title(), Paper.TITLE_PX)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Paper.rule(area)
	var drawing := Paper.picture(area, thing.picture(true), DRAWING_PX)
	if not known:
		drawing.modulate = ThingGrid.UNKNOWN
	if thing.about() != "":
		var about := Paper.text(area, thing.about(), Paper.TEXT_PX, Paper.SOFT)
		about.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## How a thing that is not found out yet gets known.
func _hint(r: RecipeDef) -> void:
	var names := PackedStringArray()
	for event in r.unlock if r != null else PackedStringArray():
		var parts := event.split(":")
		if parts.size() == 2:
			names.append(tr(("item." if parts[0] == "item" else "piece.") + parts[1]))
	if names.is_empty():
		return
	var key := "book.idea" if "item:" in "".join(r.unlock) else "book.idea_at"
	var words := tr(key).format({"things": (" %s " % tr("book.or")).join(names.slice(0, 4))})
	var hint := Paper.text(area, words, Paper.SMALL_PX, Paper.RED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## What the stack in the bag is like: weight, uses left, freshness.
func _facts() -> void:
	if thing.item == null:
		return
	var s: ItemStack = bag.inventory.slots[slot] if slot >= 0 else ItemStack.of(thing.item)
	var lines := ItemTooltip.lines(s, bag.clock_now.call())
	lines.remove_at(0)
	if not lines.is_empty() and lines[0] == thing.about():
		lines.remove_at(0)
	var words := Paper.text(area, "  ·  ".join(lines), 20, Paper.SOFT)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _needs(r: RecipeDef) -> void:
	if r == null or r.inputs.is_empty():
		var key := "book.found_only" if r == null else "book.free"
		Paper.text(area, tr(key), Paper.SMALL_PX, Paper.SOFT)
		return
	Paper.label(area, _where(r), 24, Paper.EMBER)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override(&"h_separation", 10)
	flow.add_theme_constant_override(&"v_separation", 6)
	area.add_child(flow)
	var needs := maker.needs(r)
	for i in needs.size():
		var need := needs[i]
		var def: ItemDef = maker.item_of.call(need.item)
		var there: bool = need.have >= need.qty or maker.crafting.free
		var b := Paper.button(flow, "", func() -> void: wanted.emit(need.item), Paper.SMALL_PX)
		b.icon = InventoryUi.icon_of_def(def)
		b.add_theme_constant_override(&"icon_max_width", int(NEED_PX))
		var name := tr(def.name_key if def != null else "item." + String(need.item))
		b.text = "%s\n%d / %d" % [name, need.have, need.qty]
		b.add_theme_color_override(&"font_color", Paper.GREEN if there else Paper.RED)
		if need.options > 1:
			var other := func() -> void:
				maker.crafting.cycle(r, i)
				refresh()
			Paper.button(flow, tr("book.or") + " …", other, Paper.SMALL_PX)


## "What it takes" with where and with what tool it is made.
func _where(r: RecipeDef) -> String:
	var out := tr("book.takes")
	if not r.station in [&"hand", RecipeDef.BUILDING]:
		out += "  ·  " + tr("craft.at").format({"station": tr("piece." + String(r.station))})
	if not r.tool_classes.is_empty():
		var names := r.tool_classes.map(func(c: StringName) -> String: return tr("tool." + c))
		out += "  ·  " + tr("craft.needs_tool").format({"tool": " / ".join(names)})
	return out


func _how() -> void:
	var steps := thing.steps()
	if steps.is_empty():
		return
	Paper.label(area, tr("book.how"), 24, Paper.EMBER)
	for i in steps.size():
		Paper.text(area, "%d.  %s" % [i + 1, steps[i]], 24)


func _good_for() -> void:
	if thing.item == null:
		return
	var list := BookThing.made_of(thing.id, maker.crafting)
	if list.is_empty():
		return
	Paper.label(area, tr("book.good_for"), 24, Paper.EMBER)
	var row := Paper.row(area, 6)
	var seen := {}
	for r in list:
		var id := r.output if r.piece == &"" else r.piece
		if seen.has(id) or seen.size() >= MOST_GOOD_FOR or not maker.crafting.known.has(r.id):
			continue
		seen[id] = true
		var b := Paper.button(row, "", func() -> void: wanted.emit(id))
		b.icon = picture_of(r)
		b.expand_icon = true
		b.custom_minimum_size = Vector2(SMALL_DRAWING_PX + 14.0, SMALL_DRAWING_PX + 6.0)
		for state: StringName in [&"normal", &"hover", &"pressed"]:
			var frame := Paper.theme().get_stylebox(state, &"Button").duplicate() as StyleBoxFlat
			frame.set_content_margin_all(4.0)
			b.add_theme_stylebox_override(state, frame)
	if seen.is_empty():
		Paper.text(row, tr("book.good_for_unknown"), Paper.SMALL_PX, Paper.SOFT)


static func picture_of(r: RecipeDef) -> Texture2D:
	var t := BookThing.new()
	if r.piece == &"":
		t.id = r.output
		t.item = ContentDB.item(r.output)
	else:
		t.id = r.piece
		t.piece = ContentDB.piece(r.piece)
	return t.picture() if t.item != null or t.piece != null else null


func _make_row(r: RecipeDef) -> void:
	if r == null:
		return
	var row := Paper.row(area)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var why := maker.hindrance(r)
	var key := "craft.make"
	if r.piece != &"":
		key = "book.build_here"
	elif r.inputs.is_empty():
		key = "book.give"
	_add_button(row, &"make", tr(key), start.bind(1), why != "")
	if r.piece != &"":
		return
	_add_button(row, &"many", tr("book.many").format({"n": MANY}), start.bind(MANY), why != "")
	bar = ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.custom_minimum_size = Vector2(190.0, 22.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)


func _use_row() -> void:
	if thing.item == null:
		return
	var row := Paper.row(area)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var worn := bag.worn_slot(thing.item)
	if worn != &"" and (slot < 0 or bag.selected_worn == worn):
		_add_button(row, &"unequip", tr("action.unequip"), bag.take_off_slot.bind(worn), false)
		return
	var way := String(ItemUse.kind(thing.item))
	var s: ItemStack = bag.inventory.slots[slot] if slot >= 0 else null
	if way == String(ItemUse.DRINK) and (s == null or s.liters <= 0.0):
		way = String(ItemUse.TOOL)  # into the hand, to be filled
	var use := func() -> void: use_wanted.emit(thing, slot)
	_add_button(row, &"use", tr("book.do." + way), use, use_reason() != "")
	var can := bag.shown_actions(slot)
	for a in SIDE_ACTIONS:
		if a in can:
			_add_button(row, a, tr("action." + String(a)), bag.run_action.bind(a, slot), false)


func _add_button(on: Node, id: StringName, words: String, todo: Callable, faded: bool) -> void:
	var b := Paper.button(on, words, todo)
	Paper.fade(b, faded)
	buttons[id] = b


## Why the thing cannot be used now, in words; "" when it can.
func use_reason() -> String:
	if slot < 0:
		return "" if maker.crafting.free else tr("book.no.none")
	var key: String = use_hindrance.call(slot)
	return "" if key == "" else tr(key)


## Starts to make the thing `n` times, or says why that is not possible.
func start(n: int) -> void:
	var r := thing.best(maker)
	var why := reason(r)
	if why != "":
		say(why)
	else:
		maker.begin(r, n)


## Why `r` cannot be made here and now, in words; "" when it can.
func reason(r: RecipeDef) -> String:
	var key := maker.hindrance(r)
	if key == "":
		return ""
	var parts := PackedStringArray()
	for m in maker.missing(r):
		var def: ItemDef = maker.item_of.call(m.item)
		var name := tr(def.name_key if def != null else "item." + String(m.item))
		parts.append("%d %s" % [m.n, name])
	var tools := r.tool_classes.map(func(c: StringName) -> String: return tr("tool." + c))
	return (
		tr(key)
		. format(
			{
				"parts": ", ".join(parts),
				"tool": " / ".join(tools),
				"station": tr("piece." + String(r.station)),
			}
		)
	)


func _process(_delta: float) -> void:
	if bar != null:
		bar.value = maker.share()
