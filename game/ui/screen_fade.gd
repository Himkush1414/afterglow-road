class_name ScreenFade
extends ColorRect
## A full-screen colour that fades its opacity to a target over some real
## seconds (13 §6 sleep: to black over 1.5 s, back on waking). Ignores the
## mouse; runs while the tree is paused.

var _from := 0.0
var _to := 0.0
var _left_s := 0.0
var _total_s := 0.0


func _init() -> void:
	color = Color.BLACK
	modulate.a = 0.0
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _process(delta: float) -> void:
	advance(delta)


## Starts fading to opacity `alpha` over `seconds` (0: at once).
func fade_to(alpha: float, seconds: float) -> void:
	_from = modulate.a
	_to = clampf(alpha, 0.0, 1.0)
	_total_s = maxf(seconds, 0.0)
	_left_s = _total_s
	visible = true
	if _total_s == 0.0:
		advance(0.0)


## Moves the fade on by `delta` real seconds.
func advance(delta: float) -> void:
	_left_s = maxf(_left_s - delta, 0.0)
	var t := 1.0 if _total_s <= 0.0 else 1.0 - _left_s / _total_s
	modulate.a = lerpf(_from, _to, t)
	visible = modulate.a > 0.0
