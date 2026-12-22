class_name TargetLife
extends Control
## The life left of what the held tool would strike (18 §4, Q-292): its name
## and a bar below the reticle. After a hit the lost part stays pale for a
## moment and drains. It stays KEEP_S after the target is out of view.

const SIZE_PX := Vector2(200.0, 10.0)
const TOP_PX := 28.0
const EDGE_PX := 2.0
const NAME_SIZE := 14
const KEEP_S := 1.0
## The lost part drains this share of the whole bar per second.
const DRAIN_PER_S := 0.6
## Below this the bar turns to its low colour.
const LOW := 0.3
const EDGE := Color(0.0, 0.0, 0.0, 0.6)
const FILL := Color(0.93, 0.93, 0.9, 0.95)
const FILL_LOW := Color(0.95, 0.68, 0.25, 0.95)
const LOST := Color(0.85, 0.3, 0.22, 0.9)

## The life shown now and where the drain is, 0..1.
var left := 1.0
var drain := 1.0
var name_label := Label.new()

var _key := ""
var _keep := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	name_label.add_theme_font_size_override(&"font_size", NAME_SIZE)
	name_label.add_theme_color_override(&"font_outline_color", EDGE)
	name_label.add_theme_constant_override(&"outline_size", 4)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(name_label)
	visible = false


## Shows `target` ({"name_key", "left"} as ToolTarget.about, {} for none)
## `delta` seconds after the last call.
func show_target(target: Dictionary, delta: float) -> void:
	if target.is_empty():
		_keep -= delta
	else:
		var key := str(target.name_key)
		left = clampf(float(target.left), 0.0, 1.0)
		if not visible or key != _key or left > drain:
			drain = left
		_key = key
		_keep = KEEP_S
		name_label.text = tr(key)
	drain = move_toward(drain, left, DRAIN_PER_S * delta)
	visible = _keep > 0.0
	queue_redraw()


func _draw() -> void:
	var at := Vector2((size.x - SIZE_PX.x) * 0.5, size.y * 0.5 + TOP_PX)
	name_label.position = Vector2(0.0, at.y + SIZE_PX.y + EDGE_PX)
	name_label.size.x = size.x
	draw_rect(Rect2(at, SIZE_PX).grow(EDGE_PX), EDGE)
	draw_rect(Rect2(at, Vector2(SIZE_PX.x * drain, SIZE_PX.y)), LOST)
	var fill := FILL_LOW if left < LOW else FILL
	draw_rect(Rect2(at, Vector2(SIZE_PX.x * left, SIZE_PX.y)), fill)
