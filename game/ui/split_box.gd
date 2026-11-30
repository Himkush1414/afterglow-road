class_name SplitBox
extends VBoxContainer
## The split slider (12 §5, Q-158): "How many?", a slider from 1 to n - 1
## starting at half, the chosen count, OK and Cancel.

signal confirmed(count: int)
signal cancelled

const FONT_SIZE := 14

var slider := HSlider.new()
var count_label := Label.new()
var ok_button := Button.new()
var cancel_button := Button.new()


func _init() -> void:
	var title := Label.new()
	title.text = "inv.amount"
	add_child(title)
	var row := HBoxContainer.new()
	add_child(row)
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(_v: float) -> void: _show_count())
	row.add_child(slider)
	row.add_child(count_label)
	var buttons := HBoxContainer.new()
	add_child(buttons)
	ok_button.text = "common.ok"
	cancel_button.text = "common.cancel"
	ok_button.pressed.connect(_confirm)
	cancel_button.pressed.connect(cancel)
	for b: Button in [ok_button, cancel_button]:
		buttons.add_child(b)
	for l: Control in [title, count_label, ok_button, cancel_button]:
		l.add_theme_font_size_override(&"font_size", FONT_SIZE)
	hide()


## Shows the slider for a stack of `n` (n >= 2).
func ask(n: int) -> void:
	slider.min_value = 1.0
	slider.max_value = n - 1
	slider.value = floori(n / 2.0)
	_show_count()
	show()


func cancel() -> void:
	hide()
	cancelled.emit()


func _confirm() -> void:
	hide()
	confirmed.emit(int(slider.value))


func _show_count() -> void:
	count_label.text = tr("fmt.count").format({"n": int(slider.value)})
