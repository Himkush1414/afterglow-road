extends Control
## Pause menu (18 §2): Resume, Save, Unstuck, Quit to title. Opens on the pause
## intent, closes on back or pause; pauses the scene tree (and so the game
## clock) while open. Opened over a panel (focus loss) it restores the
## panel's mode on close and the tree stays paused (Q-154). Quit to title
## saves first. Further entries arrive with their steps.

## UiState mode and panel under the menu.
var _under: Array = [UiState.Mode.GAME, &""]

@onready var resume_button: Button = %Resume
@onready var save_button: Button = %Save
@onready var unstuck_button: Button = %Unstuck
@onready var quit_button: Button = %QuitToTitle
@onready var status: Label = %Status


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	InputRouter.intent.connect(_on_intent)
	resume_button.pressed.connect(close)
	save_button.pressed.connect(_save)
	unstuck_button.pressed.connect(_unstuck)
	quit_button.pressed.connect(_quit_to_title)


func open() -> void:
	if visible:
		return
	_under = [UiState.mode, UiState.panel]
	UiState.set_mode(UiState.Mode.MENU)
	status.text = ""
	show()
	get_tree().paused = true
	resume_button.grab_focus()


func close() -> void:
	if not visible:
		return
	hide()
	UiState.set_mode(_under[0], _under[1])
	get_tree().paused = not UiState.playing()


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press":
		return
	if name == &"pause" and not visible and UiState.playing():
		open()
		InputRouter.consume()  # Esc is also back: it must not close the menu again
	elif (name == &"pause" or name == &"back") and visible:
		close()
		InputRouter.consume()


func _save() -> void:
	var ok := SaveGame.save_slot(Game.current.slot) == OK
	status.text = "pause.saved" if ok else "err.save_failed"


## Unstuck (10 §9): done closes the menu with a toast; a refusal shows why.
func _unstuck() -> void:
	var key := Game.current.unstuck()
	if key != "pause.unstuck.done":
		status.text = key
		return
	close()
	if Game.current.toasts != null:
		Game.current.toasts.show_key(key)


func _quit_to_title() -> void:
	SaveGame.save_slot(Game.current.slot)
	close()
	App.show_title()
