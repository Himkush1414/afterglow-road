class_name UiState
extends RefCounted
## The layer that owns input (18 §10): GAME, PANEL (with its kind), MENU,
## CUTSCENE or DEAD. Only GAME passes gameplay intents. Static state, reset
## when the game leaves the tree (Q-154).

enum Mode { GAME, PANEL, MENU, CUTSCENE, DEAD }

static var mode := Mode.GAME
## Kind of the open panel ("" outside PANEL).
static var panel := &""


static func set_mode(new_mode: Mode, kind := &"") -> void:
	mode = new_mode
	panel = kind if new_mode == Mode.PANEL else &""


static func playing() -> bool:
	return mode == Mode.GAME


static func reset() -> void:
	set_mode(Mode.GAME)
