extends TestCase
## HUD toasts (18 §4): at most three, newest last, each for 2.5 s; ui keys
## formatted with their placeholders.

var _t: Toasts


func before_each() -> void:
	_t = Toasts.new()
	tree.root.add_child(_t)


func after_each() -> void:
	_t.free()


func test_stack_of_three_and_expiry() -> void:
	for s: String in ["a", "b", "c", "d"]:
		_t.show_text(s)
	check_eq(_t.texts(), PackedStringArray(["b", "c", "d"]), "oldest dropped, newest last")
	_t.advance(Toasts.SHOW_S - 0.1)
	check_eq(_t.texts().size(), 3, "still shown before 2.5 s")
	_t.show_text("e")
	_t.advance(0.2)
	check_eq(_t.texts(), PackedStringArray(["e"]), "the older ones expired")


func test_keys_are_formatted() -> void:
	_t.show_key("msg.gain", {"n": 2, "item": "X"})
	check_eq(_t.texts()[0], tr("msg.gain").format({"n": 2, "item": "X"}), "placeholders filled")
	check(_t.texts()[0] != "msg.gain", "translated")
