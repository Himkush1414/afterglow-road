class_name ToolCare
extends RefCounted
## Whetstones: a worn tool with a blade is sharpened in the bag and takes back
## a share of its uses, for one use of a stone that is carried. Numbers: the
## "sharpen" object of the "gathering" tuning ("classes": the tool classes that
## can be sharpened, "share": what one use gives back of a new tool's uses).

## Tool class of a whetstone.
const STONE := &"hone"


## The "sharpen" numbers ({}: nothing can be sharpened).
static func numbers() -> Dictionary:
	return ContentDB.tuning("gathering").get("sharpen", {})


## Whether `s` is a worn tool that a stone helps.
static func is_dull(s: ItemStack, cfg: Dictionary) -> bool:
	if s == null or s.def.tool == null or s.dur < 0 or s.dur >= s.def.tool.durability:
		return false
	return String(s.def.tool.tool_class) in (cfg.get("classes", []) as Array)


## The slot of the most used whetstone in `bag`, -1 without one.
static func stone_slot(bag: Inventory) -> int:
	var best := -1
	for i in bag.slots.size():
		var s: ItemStack = bag.slots[i]
		if s == null or s.def.tool == null or s.def.tool.tool_class != STONE or s.dur == 0:
			continue
		if best < 0 or s.dur < (bag.slots[best] as ItemStack).dur:
			best = i
	return best


## What the bag panel calls with a slot of `bag`; `told`: the player's messages.
static func sharpener(bag: Inventory, told: Signal) -> Callable:
	return func(i: int) -> void: sharpen(bag, i, numbers(), told.emit)


## Sharpens the tool in slot `i` of `bag`; false when it is not dull or there
## is no stone. `tell`: Callable(key, args) for what the player reads.
static func sharpen(bag: Inventory, i: int, cfg: Dictionary, tell: Callable) -> bool:
	var s: ItemStack = bag.slots[i]
	var at := stone_slot(bag)
	if not is_dull(s, cfg) or at < 0:
		return false
	var full := s.def.tool.durability
	s.dur = mini(s.dur + ceili(float(cfg.share) * full), full)
	var stone: ItemStack = bag.slots[at]
	tell.call("msg.sharpened", {"item": TranslationServer.translate(s.def.name_key)})
	if stone.dur > 0:
		stone.dur -= 1
	if stone.dur == 0:
		var name := TranslationServer.translate(stone.def.name_key)
		tell.call("msg.stone_used_up", {"item": name})
		bag.remove(at)
	else:
		bag.changed.emit()
	return true
