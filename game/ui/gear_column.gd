class_name GearColumn
extends GridContainer
## What is worn (12 §9, 18 §6): one button per slot (Equipment.SLOTS) with
## a drawing of what is worn there, or the name of the empty slot; the selected
## slot is drawn with the given selected style.

signal slot_pressed(slot: StringName)

const SLOT_W := 104
const SLOT_H := 92

## Slot -> its button.
var buttons := {}


func _init() -> void:
	columns = Equipment.SLOTS.size()
	add_theme_constant_override(&"h_separation", 8)
	for slot in Equipment.SLOTS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
		b.clip_text = true
		b.add_theme_font_size_override(&"font_size", 19)
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(func() -> void: slot_pressed.emit(slot))
		add_child(b)
		buttons[slot] = b


## Fills every slot from `eq`; `selected` is drawn with `selected_style`,
## the others with `style`.
func show_worn(
	eq: Equipment, selected: StringName, style: StyleBox, selected_style: StyleBox
) -> void:
	for slot: StringName in buttons:
		var b: Button = buttons[slot]
		var s: ItemStack = eq.worn[slot] if eq != null else null
		InventoryUi.show_stack(b, s)
		if s == null:
			b.text = tr("inv.slot." + String(slot))
		for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
			b.add_theme_stylebox_override(state, selected_style if slot == selected else style)
