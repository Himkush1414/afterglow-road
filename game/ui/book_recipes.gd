class_name BookRecipes
extends RefCounted
## The written advice of the content for the book's chapter of notes.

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
