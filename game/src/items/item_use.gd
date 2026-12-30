class_name ItemUse
extends RefCounted
## What using a thing means: every item can be used in one way, from the book
## as well as with the keys. Some ways happen in the bag (eating, putting on
## clothes), the others need the hands: then the thing goes to the belt and
## into the hand, and the player goes on in the world.

const EAT := &"eat"
const HEAL := &"heal"
const DRINK := &"drink"
const WEAR := &"wear"
const HONE := &"hone"
const PLACE := &"place"
## Makes fire at a fireplace.
const IGNITE := &"ignite"
## Heard by everything around.
const CALL := &"call"
## A light to carry.
const LAMP := &"lamp"
const TOOL := &"tool"
const WEAPON := &"weapon"
const SHOOT := &"shoot"
const AMMO := &"ammo"
const FISH := &"fish"
## Burns: laid into a fire by hand.
const FUEL := &"fuel"
## Only good for making other things.
const STUFF := &"stuff"

const ALL: Array[StringName] = [
	EAT,
	HEAL,
	DRINK,
	WEAR,
	HONE,
	PLACE,
	IGNITE,
	CALL,
	LAMP,
	TOOL,
	WEAPON,
	SHOOT,
	AMMO,
	FISH,
	FUEL,
	STUFF,
]
## These happen in the bag; the others need the hands.
const IN_THE_BAG: Array[StringName] = [EAT, HEAL, DRINK, WEAR, HONE, CALL]
const BY_CLASS := {
	&"ignite": IGNITE,
	&"light": LAMP,
	&"hone": HONE,
	&"water": DRINK,
	&"fish": FISH,
	&"slash": WEAPON,
	&"stab": WEAPON,
	&"sling": SHOOT,
	&"bow": SHOOT,
}


## The way `d` is used.
static func kind(d: ItemDef) -> StringName:
	match String(d.effect.get("kind", "")):
		"heal":
			return HEAL
		"food":
			return EAT
		"container":
			return DRINK
		"clothing", "bag":
			return WEAR
		"ignite":
			return IGNITE
		"call":
			return CALL
	if d.place_piece != &"":
		return PLACE
	if d.tool != null:
		return BY_CLASS.get(d.tool.tool_class, TOOL)
	if not d.flight.is_empty():
		return AMMO
	return FUEL if d.fuel_class != &"" else STUFF


## Why the stack in slot `i` of `p`'s bag cannot be used now: a text key, or
## "" when it can.
static func hindrance(p: Player, i: int) -> String:
	var s: ItemStack = p.inventory.slots[i]
	match kind(s.def):
		EAT:
			if s.fresh_left_gmin(p.clock_now.call()) <= 0.0:
				return "book.no.spoiled"
		DRINK:
			if s.liters <= 0.0:
				return "book.no.empty"
		HONE:
			if dull_slot(p.inventory) < 0:
				return "book.no.sharp"
		AMMO:
			if shooter_slot(p.inventory, s.def) < 0:
				return "book.no.bow"
	return ""


## Uses the stack in slot `i` of `p`'s bag; false when nothing happened. What
## needs the hands is only to be called while playing (not over a panel).
static func use(p: Player, i: int) -> bool:
	var s: ItemStack = p.inventory.slots[i] if i >= 0 and i < p.inventory.slots.size() else null
	if s == null or hindrance(p, i) != "":
		return false
	match kind(s.def):
		EAT, HEAL:
			return p.consumer.use_slot(p.inventory, i, p.clock_now.call())
		DRINK:
			return p.drink_from(s)
		WEAR:
			return p.equip_slot(i)
		CALL:
			return call_out(p, s.def)
		HONE:
			var dull := dull_slot(p.inventory)
			return ToolCare.sharpen(p.inventory, dull, ToolCare.numbers(), p.message.emit)
		AMMO:
			return take_in_hand(p, shooter_slot(p.inventory, s.def))
		PLACE:
			if not take_in_hand(p, i):
				return false
			if not p.placing():
				p.toggle_placement()
			return true
		LAMP:
			if not take_in_hand(p, i):
				return false
			if not TorchRules.is_lit(s, p.clock_now.call()):
				p.fire_use.light_in_hand()
			return true
	return take_in_hand(p, i)


## `p` makes the noise `d` is for; false when it is for none.
static func call_out(p: Player, d: ItemDef) -> bool:
	if kind(d) != CALL:
		return false
	p.called.emit(String(d.id), float(d.effect.get("reach_m", 0.0)))
	return true


## Takes the stack in slot `i` into the hand; from the bag it goes to the belt
## first: into a free place there, else it changes places with what is held.
static func take_in_hand(p: Player, i: int) -> bool:
	var bag := p.inventory
	if i < 0 or i >= bag.slots.size() or bag.slots[i] == null:
		return false
	var to := i
	if i >= bag.belt_slots:
		to = belt_place(p)
		if to < 0:
			return false
		if p.held_slot == to:
			p.belt.put_away()
		bag.move(i, to)
	if p.held_slot != to:
		p.belt.select(to)
	return p.held_slot == to


## Where on the belt something taken from the bag goes; -1 without a belt.
static func belt_place(p: Player) -> int:
	var bag := p.inventory
	for n in bag.belt_slots:
		if bag.slots[n] == null:
			return n
	return p.held_slot if p.held_slot >= 0 else bag.belt_slots - 1


## The slot of the first tool in `bag` that a whetstone helps, or -1.
static func dull_slot(bag: Inventory) -> int:
	var cfg := ToolCare.numbers()
	for i in bag.slots.size():
		if ToolCare.is_dull(bag.slots[i], cfg):
			return i
	return -1


## The slot of what shoots `ammo`, or -1.
static func shooter_slot(bag: Inventory, ammo: ItemDef) -> int:
	for i in bag.slots.size():
		var s: ItemStack = bag.slots[i]
		if s == null or kind(s.def) != SHOOT:
			continue
		var w := s.def.weapon
		if w.get("ammo", "") == ammo.id or String(ammo.id) in w.get("better_ammo", []):
			return i
	return -1
