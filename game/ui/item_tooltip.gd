class_name ItemTooltip
extends RefCounted
## Tooltip lines of a stack (12 §9, text rule 2, Q-156, Q-157), in order:
## name, description (when its text exists), weight of the stack, stack
## size (stackable items), uses left (tools with durability; igniters count
## what is left), tier (gathering tools), water, burn time and fuel class, then the
## effect words: keeps / spoiled, food word, drink, may sicken, heals,
## warmth, sheds rain / dry feet, carries, carried on the shoulder. Every
## line is interface or content text.

## Tool class whose uses read as "n left".
const COUNTED_CLASS := &"ignite"
## Tool classes whose tier is shown (the gathering tools, 14 §2).
const TIER_CLASSES: Array[StringName] = [&"chop", &"mine", &"hammer", &"cut", &"dig", &"saw"]
## Food words by hunger (text rule 2): up to the first "a mouthful", up to
## the second "a small meal", above "a full meal".
const FOOD_LITTLE_MAX := 6.0
const FOOD_SOME_MAX := 12.0
## Freshness under this many game hours is shown in hours, else in days.
const HOURS_SHOWN_BELOW := 48.0
## Weights under this are shown in grams: "2 g", not "0 kg".
const GRAMS_BELOW_KG := 0.095


## Lines for `s` at game minute `now_gmin` (freshness counts from it).
static func lines(s: ItemStack, now_gmin := 0.0) -> PackedStringArray:
	var d := s.def
	var e := d.effect
	var out := PackedStringArray([_tr(d.name_key)])
	var desc := d.name_key + ".desc"
	if _tr(desc) != desc:
		out.append(_tr(desc))
	out.append(weight_text(s.weight_kg()))
	if ItemStack.stackable(d):
		out.append(_tr("tip.stack").format({"n": d.stack}))
	if d.tool != null and d.tool.durability > 0:
		if d.tool.tool_class == COUNTED_CLASS:
			out.append(_tr("tip.matches").format({"n": s.dur}))
		else:
			out.append(_tr("tip.uses").format({"n": s.dur, "max": d.tool.durability}))
	if d.tool != null and d.tool.tool_class in TIER_CLASSES:
		var tier := "tip.tool.tier%d" % d.tool.tier
		if _tr(tier) != tier:
			out.append(_tr(tier))
	if ItemStack.holds_water(d):
		out.append_array(_water(s, float(e.liters)))
	if d.fuel_class != &"":
		out.append(_tr("tip.burns").format({"min": roundi(d.fuel_gmin)}))
		out.append(_tr("tip.fuel." + String(d.fuel_class).to_lower()))
	if ItemStack.is_perishable(d):
		out.append(_keeps(s.fresh_left_gmin(now_gmin)))
	elif d.category == &"food":
		out.append(_tr("tip.keeps.never"))
	var hunger := float(e.get("hunger", 0.0))
	if hunger > 0.0:
		var word := "tip.food.full"
		if hunger <= FOOD_LITTLE_MAX:
			word = "tip.food.little"
		elif hunger <= FOOD_SOME_MAX:
			word = "tip.food.some"
		out.append(_tr(word))
	for rule: Array in [["thirst", "tip.drink"], ["illness_chance", "tip.may_sicken"]]:
		if float(e.get(rule[0], 0.0)) > 0.0:
			out.append(_tr(rule[1]))
	if float(e.get("health", 0.0)) > 0.0:
		out.append(_tr("tip.heals"))
	if float(e.get("warmth_c", 0.0)) > 0.0:
		out.append(_tr("tip.warmth").format({"n": roundi(float(e.warmth_c))}))
	if float(e.get("wet_gain_mult", 1.0)) < 1.0:
		out.append(_tr("tip.dry_feet" if e.get("slot", "") == "feet" else "tip.sheds_rain"))
	var slots_add := int(e.get("slots_add", 0))
	var kg_add := float(e.get("kg_add", 0.0))
	if slots_add > 0 or kg_add > 0.0:
		var more := {"slots": slots_add, "kg": InventoryUi.kg_text(kg_add)}
		out.append(_tr("tip.carry_more").format(more))
	if d.hold == &"carry":
		out.append(_tr("tip.carried"))
	return out


## Water line(s): litres and kind, or the capacity and "Empty".
static func _water(s: ItemStack, cap: float) -> PackedStringArray:
	var cap_text := InventoryUi.kg_text(cap)
	if s.liters <= 0.0:
		return PackedStringArray(
			[_tr("tip.holds").format({"cap": cap_text}), _tr("tip.water.empty")]
		)
	var kind := _tr("tip.water.clean" if s.clean else "tip.water.dirty")
	var args := {"l": InventoryUi.kg_text(s.liters), "cap": cap_text, "kind": kind}
	return PackedStringArray([_tr("tip.water").format(args)])


## "Keeps {time}" for `left_gmin` game minutes, or "Spoiled" past it.
static func _keeps(left_gmin: float) -> String:
	if left_gmin <= 0.0:
		return _tr("tip.spoiled")
	var hours := left_gmin / 60.0
	var time := ""
	if hours < HOURS_SHOWN_BELOW:
		time = _tr("fmt.hours").format({"n": maxi(1, ceili(hours))})
	else:
		time = _tr("fmt.days").format({"n": floori(hours / 24.0)})
	return _tr("tip.keeps").format({"time": time})


static func weight_text(kg: float) -> String:
	if kg < GRAMS_BELOW_KG:
		return _tr("tip.weight_g").format({"g": roundi(kg * 1000.0)})
	return _tr("tip.weight").format({"kg": InventoryUi.kg_text(kg)})


static func _tr(key: String) -> String:
	return TranslationServer.translate(key)
