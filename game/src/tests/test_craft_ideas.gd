extends TestCase
## The line that tells of a new thing to make.


func _recipe(id: StringName) -> RecipeDef:
	var r := RecipeDef.new()
	r.id = id
	r.piece_name = "piece.tent"
	return r


func test_two_ways_to_one_thing_are_told_once() -> void:
	var c := PlayerCrafting.new()
	var toasts := Toasts.new()
	tree.root.add_child(toasts)
	c._toasts = toasts
	c._on_learned(_recipe(&"one"))
	c._on_learned(_recipe(&"two"))
	check_eq(toasts.texts().size(), 1, "one line")
	toasts.advance(Toasts.SHOW_S + 0.1)
	c._on_learned(_recipe(&"three"))
	check_eq(toasts.texts().size(), 1, "told again once the line is gone")
	toasts.free()
