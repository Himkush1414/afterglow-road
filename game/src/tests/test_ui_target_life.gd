extends TestCase
## TargetLife: the bar follows the target's life, drains after a hit, stays a
## moment without a target and starts afresh on another one.

var _bar: TargetLife


func before_each() -> void:
	_bar = TargetLife.new()
	tree.root.add_child(_bar)


func after_each() -> void:
	_bar.free()


func _see(left: float, delta := 0.1, key := "prompt.look") -> void:
	_bar.show_target({"name_key": key, "left": left}, delta)


func test_a_hit_drains_the_bar() -> void:
	check(not _bar.visible, "hidden at first")
	_see(1.0)
	check(_bar.visible, "shown with a target")
	check_eq(_bar.name_label.text, tr("prompt.look"), "its name")
	_see(0.7)
	check_near(_bar.left, 0.7, 1e-6, "the life at once")
	check(_bar.drain > 0.9, "the lost part still shows")
	for i in 10:
		_see(0.7)
	check_near(_bar.drain, 0.7, 1e-6, "then it is gone")


func test_it_stays_a_moment_and_starts_afresh() -> void:
	_see(0.4)
	_bar.show_target({}, TargetLife.KEEP_S * 0.5)
	check(_bar.visible, "still there")
	_bar.show_target({}, TargetLife.KEEP_S)
	check(not _bar.visible, "gone")
	_see(1.0)
	_see(0.5, 0.0, "prompt.take")
	check_near(_bar.drain, 0.5, 1e-6, "another target does not drain from the last one")
