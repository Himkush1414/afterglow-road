class_name GearColumn
extends VBoxContainer
## The bag panel's equipment column (12 §9, 18 §6): one button per worn
## slot (Equipment.SLOTS) with the slot's name and what is worn there; the
## selected slot is drawn with the given selected style.

signal slot_pressed(slot: StringName)

const SLOT_W := 136
const SLOT_H := 48

## Slot -> its button.
var buttons := {}


func _init() -> void:
	for slot in Equipment.SLOTS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
		b.clip_text = true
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
		b.text = tr("inv.slot." + String(slot))
		if s != null:
			b.text += "\n" + tr(s.def.name_key)
		for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
			b.add_theme_stylebox_override(state, selected_style if slot == selected else style)
