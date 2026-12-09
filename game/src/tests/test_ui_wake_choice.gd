extends TestCase
## The way-home choice (13 §7): home is the default (focus and back), here
## is the other button; paused while open.

var _ui: WakeChoicePanel
var _chosen: Array = []


func before_each() -> void:
	_ui = WakeChoicePanel.new()
	tree.root.add_child(_ui)
	_chosen.clear()
	_ui.chosen.connect(func(home: bool) -> void: _chosen.append(home))


func after_each() -> void:
	_ui.free()
	UiState.reset()
	tree.paused = false


func test_choices() -> void:
	_ui.open()
	check(_ui.visible and tree.paused and UiState.panel == WakeChoicePanel.KIND, "open")
	await tree.process_frame
	check(_ui.home_button.has_focus(), "home is the default")
	_ui.here_button.pressed.emit()
	check_eq(_chosen, [false], "here")
	check(not _ui.visible and not tree.paused, "closed")
	_ui.open()
	InputRouter.intent.emit(&"back", &"press")
	check_eq(_chosen, [false, true], "back chooses home")
