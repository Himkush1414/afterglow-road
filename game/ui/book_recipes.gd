class_name BookRecipes
extends RefCounted
## The book's pages about making things (15 §3): written advice of the
## content, then every known recipe, a chapter for each place where things
## are made, with what it takes. What is not known yet is only counted.

## Chapters in the order they are read; other stations follow.
const FIRST: Array[StringName] = [
	&"hand", &"workbench", &"chopping_block", &"campfire", &"drying_rack", &"furnace", &"kiln"
]
const PIECE := &"piece"
const ITEM_ICONS := "assets/icons/items/item_"
const PIECE_ICONS := "assets/icons/pieces/piece_"
## Advice: "book.guide.1.title" with "book.guide.1.text", 2, 3 and so on.
const GUIDE := "book.guide.%d.%s"
const GUIDE_MOST := 40


## [{"title", "text"}] of the written advice.
static func guide() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(1, GUIDE_MOST):
		var key := GUIDE % [i, "title"]
		var title := String(TranslationServer.translate(key))
		if title == key:
			break
		var text := String(TranslationServer.translate(GUIDE % [i, "text"]))
		out.append({"title": title, "text": text})
	return out


## [{"title", "rows": [{"name", "note", "icon"}]}]: what `c` knows.
static func chapters(c: Crafting) -> Array[Dictionary]:
	var by := {}
	for id in FIRST:
		by[id] = [] as Array[Dictionary]
	for r in c.all():
		if not c.known.has(r.id):
			continue
		var at := r.station
		if r.piece != &"":
			at = RecipeDef.BUILDING if at == RecipeDef.BUILDING else PIECE
		(by.get_or_add(at, [] as Array[Dictionary]) as Array[Dictionary]).append(row(r))
	var last: Array[Dictionary] = []
	for id: StringName in [PIECE, RecipeDef.BUILDING]:
		if by.has(id):
			last.append({"title": title_of(id), "rows": by[id]})
			by.erase(id)
	var out: Array[Dictionary] = []
	for id: StringName in by:
		if not (by[id] as Array).is_empty():
			out.append({"title": title_of(id), "rows": by[id]})
	out.append_array(last)
	return out


## How many recipes `c` does not know yet.
static func unknown(c: Crafting) -> int:
	return c.all().size() - c.known.size()


static func title_of(id: StringName) -> String:
	match id:
		&"hand":
			return String(TranslationServer.translate("craft.tab.hand"))
		PIECE:
			return String(TranslationServer.translate("book.camp"))
		RecipeDef.BUILDING:
			return String(TranslationServer.translate("build.title"))
	var place := String(TranslationServer.translate("piece." + String(id)))
	return String(TranslationServer.translate("craft.at")).format({"station": place})


## One line: what is made, and below it what it takes.
static func row(r: RecipeDef) -> Dictionary:
	var parts := PackedStringArray()
	for options: Array in r.inputs:
		var either := PackedStringArray()
		for o: Dictionary in options:
			either.append("%d %s" % [int(o.qty), _thing(StringName(str(o.item)))])
		parts.append((" %s " % TranslationServer.translate("book.or")).join(either))
	var note := ", ".join(parts)
	for t: StringName in r.tool_classes.slice(0, 1):
		note += "  (%s)" % TranslationServer.translate("tool." + String(t))
	var shown := (
		String(TranslationServer.translate(r.piece_name)) if r.piece != &"" else _thing(r.output)
	)
	if r.qty > 1:
		shown += "  " + String(TranslationServer.translate("fmt.count")).format({"n": r.qty})
	return {"name": shown, "note": note, "icon": _icon(r)}


static func _thing(id: StringName) -> String:
	var def := ContentDB.item(id)
	return String(TranslationServer.translate(def.name_key if def != null else "item." + id))


static func _icon(r: RecipeDef) -> Texture2D:
	var file := ITEM_ICONS + String(r.output) if r.piece == &"" else PIECE_ICONS + String(r.piece)
	var path := ContentDB.root.path_join(file + ".png")
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
