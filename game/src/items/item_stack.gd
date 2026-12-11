class_name ItemStack
extends RefCounted
## n of one item with its per-stack state (04 §3.2 ItemStackSave, 12 §5):
## durability (tools), creation time (perishables), water (containers),
## lit-until time (torches) and garment colour variant.

## Water weight, kg per litre (12 §5 load).
const WATER_KG_PER_L := 1.0

var def: ItemDef
var n := 1
## Durability left; -1 when the item is not a tool.
var dur := -1
## Creation time in game minutes of the oldest unit; -1 when not perishable.
var t0 := -1.0
var liters := 0.0
var clean := false
## Game minute the torch burns until; -1 when unlit.
var lit_until := -1.0
var variant := -1


## A new stack of `count` units of `item`: a tool at full durability, a
## perishable created at `now_gmin`.
static func of(item: ItemDef, count := 1, now_gmin := 0.0) -> ItemStack:
	var s := ItemStack.new()
	s.def = item
	s.n = count
	if item.tool != null:
		s.dur = item.tool.durability
	if is_perishable(item):
		s.t0 = now_gmin
	return s


static func is_perishable(item: ItemDef) -> bool:
	return float(item.effect.get("spoil_gh", 0.0)) > 0.0


## Game minutes until this stack spoils at `now_gmin` (<= 0: spoiled);
## INF when the item does not spoil.
func fresh_left_gmin(now_gmin: float) -> float:
	if not is_perishable(def):
		return INF
	return t0 + float(def.effect.spoil_gh) * 60.0 - now_gmin


## Whether the item holds water (a container with litres).
static func holds_water(item: ItemDef) -> bool:
	return item.effect.get("kind", "") == "container" and item.effect.has("liters")


## Whether units of this item can share a slot (12 §5): stack size above 1,
## and not a tool, a garment or a water container.
static func stackable(item: ItemDef) -> bool:
	return (
		item.stack > 1
		and item.tool == null
		and item.category != &"clothing"
		and not holds_water(item)
	)


func weight_kg() -> float:
	return def.weight_kg * n + liters * WATER_KG_PER_L


## How many units of `other` this stack can take (0 when they cannot merge;
## a burning stack merges only with one that burns until the same time).
func room_for(other: ItemStack) -> int:
	if (
		other.def != def
		or not stackable(def)
		or variant != other.variant
		or lit_until != other.lit_until
	):
		return 0
	return maxi(0, def.stack - n)


## Moves as many units of `other` as fit into this stack; returns how many
## moved. A perishable keeps the oldest creation time.
func merge(other: ItemStack) -> int:
	var moved := mini(room_for(other), other.n)
	if moved > 0:
		if t0 >= 0.0 and other.t0 >= 0.0:
			t0 = minf(t0, other.t0)
		n += moved
		other.n -= moved
	return moved


## Takes `count` units off into a new stack with the same state (null when
## count is not between 1 and n - 1).
func split(count: int) -> ItemStack:
	if count < 1 or count >= n:
		return null
	var part := duplicate_stack()
	part.n = count
	n -= count
	return part


func duplicate_stack() -> ItemStack:
	var s := ItemStack.new()
	s.def = def
	s.n = n
	s.dur = dur
	s.t0 = t0
	s.liters = liters
	s.clean = clean
	s.lit_until = lit_until
	s.variant = variant
	return s


## The save form: only the fields that apply (04 §3.2).
func to_save() -> Dictionary:
	var d := {"id": String(def.id), "n": n}
	if dur >= 0:
		d["dur"] = dur
	if t0 >= 0.0:
		d["t0"] = t0
	if holds_water(def):
		d["liters"] = liters
		d["clean"] = clean
	if lit_until >= 0.0:
		d["lit_until"] = lit_until
	if variant >= 0:
		d["var"] = variant
	return d


## A stack from its save form with `lookup` (StringName -> ItemDef, e.g.
## ContentDB.item); null for an unknown item or a count below 1.
static func from_save(d: Dictionary, lookup: Callable) -> ItemStack:
	var item: ItemDef = lookup.call(StringName(String(d.get("id", ""))))
	var count := int(d.get("n", 0))
	if item == null or count < 1:
		return null
	var s := ItemStack.new()
	s.def = item
	s.n = mini(count, maxi(1, item.stack))
	s.dur = int(d.get("dur", -1))
	s.t0 = float(d.get("t0", -1.0))
	s.liters = float(d.get("liters", 0.0))
	s.clean = bool(d.get("clean", false))
	s.lit_until = float(d.get("lit_until", -1.0))
	s.variant = int(d.get("var", -1))
	return s
