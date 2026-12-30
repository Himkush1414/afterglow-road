class_name BookPictures
extends RefCounted
## The pages of the notes with the pictures the player found on old stones:
## one page with all of them in their order, where those not found yet are
## empty frames, then one page for each that was found.


## `records`: [{title, text, picture (a path), known}] in the order of the
## story; `number`: that of the first page. Empty when nothing was found.
static func pages(records: Array, number: int) -> Array[BookText]:
	var out: Array[BookText] = []
	var known := records.filter(func(r: Dictionary) -> bool: return r.known)
	if known.is_empty():
		return out
	var all := BookText.new(_tr("book.pictures"), [], number)
	all.text = _tr("book.pictures.count").format({"n": known.size(), "of": records.size()})
	for r: Dictionary in records:
		all.tiles.append(_texture(r) if r.known else null)
	out.append(all)
	for r: Dictionary in known:
		var one := BookText.new(_tr(r.title), [], number + out.size())
		one.picture = _texture(r)
		one.text = _tr(r.text)
		out.append(one)
	return out


static func _texture(r: Dictionary) -> Texture2D:
	return load(String(r.picture)) as Texture2D


static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
