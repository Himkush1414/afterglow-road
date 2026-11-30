class_name ItemTooltip
extends RefCounted
## Tooltip lines of a stack (12 §9, text rule 2, Q-156), in order: name,
## description (when its text exists), weight of the stack, stack size
## (stackable items), uses left (tools with durability; igniters count
## what is left), burn time and fuel class. Every line is interface or
## content text.

## Tool class whose uses read as "n left".
const COUNTED_CLASS := &"ignite"


static func lines(s: ItemStack) -> PackedStringArray:
	var d := s.def
	var out := PackedStringArray([_tr(d.name_key)])
	var desc := d.name_key + ".desc"
	if _tr(desc) != desc:
		out.append(_tr(desc))
	out.append(_tr("tip.weight").format({"kg": InventoryUi.kg_text(s.weight_kg())}))
	if ItemStack.stackable(d):
		out.append(_tr("tip.stack").format({"n": d.stack}))
	if d.tool != null and d.tool.durability > 0:
		if d.tool.tool_class == COUNTED_CLASS:
			out.append(_tr("tip.matches").format({"n": s.dur}))
		else:
			out.append(_tr("tip.uses").format({"n": s.dur, "max": d.tool.durability}))
	if d.fuel_class != &"":
		out.append(_tr("tip.burns").format({"min": roundi(d.fuel_gmin)}))
		out.append(_tr("tip.fuel." + String(d.fuel_class).to_lower()))
	return out


static func _tr(key: String) -> String:
	return TranslationServer.translate(key)
