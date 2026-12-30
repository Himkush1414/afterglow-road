class_name BookThing
extends RefCounted
## One thing the book tells about: an item or a piece to set up, with its
## drawing, what it is for, all ways to make it and what it is good for.

## Chapters that hold things, in their order in the book.
const CHAPTERS: Array[StringName] = [
	&"tools", &"hunt", &"fire", &"food", &"wear", &"camp", &"home", &"stuff"
]
const BY_USE := {
	ItemUse.EAT: &"food",
	ItemUse.HEAL: &"food",
	ItemUse.WEAR: &"wear",
	ItemUse.IGNITE: &"fire",
	ItemUse.LAMP: &"fire",
	ItemUse.WEAPON: &"hunt",
	ItemUse.SHOOT: &"hunt",
	ItemUse.AMMO: &"hunt",
	ItemUse.FISH: &"hunt",
	ItemUse.CALL: &"tools",
	ItemUse.TOOL: &"tools",
	ItemUse.HONE: &"tools",
	ItemUse.DRINK: &"camp",
	ItemUse.PLACE: &"camp",
}
const DRAWINGS := "assets/drawings/"

var id: StringName
## One of the two is null.
var item: ItemDef
var piece: PieceDef
var recipes: Array[RecipeDef] = []


## Everything in the content: the items, then the pieces that no item stands
## for. `c` gives the recipes.
static func all(c: Crafting) -> Array[BookThing]:
	var out: Array[BookThing] = []
	var by := {}
	var stands_for := {}
	for key: String in ContentDB.ids("items"):
		var t := BookThing.new()
		t.id = StringName(key)
		t.item = ContentDB.item(t.id)
		stands_for[t.item.place_piece] = true
		by["i:" + key] = t
		out.append(t)
	for key: String in ContentDB.ids("pieces"):
		var p := ContentDB.piece(StringName(key))
		if stands_for.has(p.id) or p.scene == "" or (p.use == &"" and not builds(p)):
			continue
		var t := BookThing.new()
		t.id = p.id
		t.piece = p
		by["p:" + key] = t
		out.append(t)
	for r in c.all():
		var t: BookThing = by.get("i:" + r.output if r.piece == &"" else "p:" + r.piece)
		if t != null:
			t.recipes.append(r)
	return out


static func builds(p: PieceDef) -> bool:
	return Structure.PLACES.has(p.slot)


func chapter() -> StringName:
	if piece != null:
		if builds(piece):
			return &"home"
		if piece.use == Camp.BLOCK:
			return &"home"
		return &"fire" if piece.use in [Camp.FIRE, Camp.LAMP] else &"camp"
	return BY_USE.get(ItemUse.kind(item), &"stuff")


func title() -> String:
	return _tr(item.name_key if item != null else piece.name_key)


## One line about it; "" when the content has none.
func about() -> String:
	var key := (item.name_key if item != null else piece.name_key) + ".desc"
	var words := _tr(key)
	return "" if words == key else words


## Its drawing; the small icon while there is none.
func picture(large := false) -> Texture2D:
	var kind := "item_" if item != null else "piece_"
	var name := kind + String(id)
	var folder := "assets/icons/%ss/" % kind.trim_suffix("_")
	for file: String in [DRAWINGS + name + ("_big" if large else ""), folder + name]:
		var path := ContentDB.root.path_join(file + ".png")
		if ResourceLoader.exists(path):
			return load(path) as Texture2D
	return null


## How it is used, as steps: text keys "book.how.<use>.<n>".
func steps() -> PackedStringArray:
	var way := String(ItemUse.kind(item)) if item != null else _piece_way()
	var out := PackedStringArray()
	for n in range(1, 6):
		var key := "book.how.%s.%d" % [way, n]
		var words := _tr(key)
		if words == key:
			break
		out.append(words.format(_keys()))
	return out


func _piece_way() -> String:
	return "build" if builds(piece) else "piece_" + String(piece.use)


## The keys as the player has them, for the steps.
static func _keys() -> Dictionary:
	var out := {}
	for name: String in ["interact", "primary", "secondary", "drop", "rotate_cw", "back"]:
		var words := InputRouter.glyph_text(StringName(name))
		out[name] = words if words != "" else _tr("intent." + name)
	return out


## Whether the player has had it or knows a way to make it.
func known(c: Crafting) -> bool:
	if c.free or (item != null and c.has_met("item:" + String(id))):
		return true
	return recipes.any(func(r: RecipeDef) -> bool: return c.known.has(r.id))


## The recipe to show: one that works now, else a known one, else the first;
## null when it is only found.
func best(m: Maker) -> RecipeDef:
	var out: RecipeDef = null
	for r in recipes:
		if m.hindrance(r) == "":
			return r
		if out == null or (m.crafting.known.has(r.id) and not m.crafting.known.has(out.id)):
			out = r
	return out


## Recipes that take the item `what`.
static func made_of(what: StringName, c: Crafting) -> Array[RecipeDef]:
	return c.all().filter(
		func(r: RecipeDef) -> bool:
			for options: Array in r.inputs:
				for o: Dictionary in options:
					if StringName(str(o.item)) == what:
						return true
			return false
	)


static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
