class_name BagButton
extends Button
## The touch Bag button (18 §3.4, Q-160): shown only while the active device
## is touch, centred at X_PCT, Y_PCT of the screen with a side of SIZE_PCT
## of its height; a tap sends the inventory intent. The touch controls
## (P16-03) take it over with their layout editor and safe area.

const X_PCT := 0.95
const Y_PCT := 0.08
const SIZE_PCT := 0.09


func _init() -> void:
	text = "intent.inventory"
	focus_mode = Control.FOCUS_NONE
	pressed.connect(func() -> void: InputRouter.press(&"inventory"))


func _ready() -> void:
	InputRouter.device_changed.connect(_on_device_changed)
	get_viewport().size_changed.connect(place)
	_on_device_changed(InputRouter.device)
	place()


func _exit_tree() -> void:
	if InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.disconnect(_on_device_changed)


## Sets the button's rectangle from the screen size.
func place() -> void:
	var screen := get_viewport_rect().size
	var side := screen.y * SIZE_PCT
	size = Vector2(side, side)
	position = Vector2(screen.x * X_PCT, screen.y * Y_PCT) - size * 0.5


func _on_device_changed(device: int) -> void:
	visible = device == InputRouter.Device.TOUCH
