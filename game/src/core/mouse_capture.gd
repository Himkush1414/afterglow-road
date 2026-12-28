class_name MouseCapture
extends Node
## Captures the mouse cursor during play (Q-147): while `game` has a player,
## the tree is not paused, the window has focus and the active device is
## not touch; visible otherwise and when this node leaves the tree. Runs
## while paused, so the pause menu gets its cursor back.

## True while something in play is there to be clicked (the large map).
static var pointer := false

var game: Game


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	var want := wants_capture(
		game != null and game.player != null,
		get_tree().paused,
		DisplayServer.window_is_focused(),
		InputRouter.device == InputRouter.Device.TOUCH
	)
	var mode := Input.MOUSE_MODE_CAPTURED if want and not pointer else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The capture rule (see the file comment).
static func wants_capture(has_player: bool, paused: bool, focused: bool, touch: bool) -> bool:
	return has_player and not paused and focused and not touch
