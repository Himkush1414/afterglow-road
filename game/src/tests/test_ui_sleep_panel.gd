extends TestCase
## The sleep choice panel (13 §6, §9): quality line, until morning, rest
## hours from the slider, back closes; paused while open.

var _ui: SleepPanel
var _chosen: Array = []


func before_each() -> void:
	_ui = SleepPanel.new()
	tree.root.add_child(_ui)
	_chosen.clear()
	_ui.chosen.connect(func(at: Dictionary, h: float) -> void: _chosen.append([at.uid, h]))


func after_each() -> void:
	_ui.free()
	UiState.reset()
	tree.paused = false


func test_choose_a_rest_of_some_hours() -> void:
	_ui.open_for({"uid": 4}, "sleep.quality.fair", 10)
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(UiState.panel, SleepPanel.KIND, "panel state")
	check(_ui.quality_label.text.ends_with(tr("sleep.quality.fair")), _ui.quality_label.text)
	check_eq(_ui.rest_button.text, tr("sleep.rest").format({"hours": 8}), "8 h by default")
	_ui.hours_slider.value = 3.0
	check_eq(_ui.rest_button.text, tr("sleep.rest").format({"hours": 3}), "follows the slider")
	_ui.hours_slider.value = 40.0
	check_eq(int(_ui.hours_slider.value), 10, "at most the longest rest")
	_ui.hours_slider.value = 3.0
	_ui.rest_button.pressed.emit()
	check_eq(_chosen, [[4, 3.0]], "rest 3 h chosen")
	check(not _ui.visible and not tree.paused, "closed")


func test_until_morning_and_back() -> void:
	_ui.open_for({"uid": 1}, "sleep.quality.good", 4)
	check_eq(int(_ui.hours_slider.value), 4, "default capped at the longest rest")
	_ui.morning_button.pressed.emit()
	check_eq(_chosen, [[1, -1.0]], "until morning")
	_ui.open_for({"uid": 2}, "sleep.quality.rough", 4)
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and not tree.paused, "back closes")
	check_eq(_chosen.size(), 1, "nothing chosen")
