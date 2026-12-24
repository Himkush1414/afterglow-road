class_name WaterRules
extends RefCounted
## Water in containers (12 §6, Q-165): fill, drink, pour. A container holds
## one kind, clean or unboiled; mixing clean with unboiled gives unboiled.
## Numbers: the "drink" tuning group.

const KEYS: Array[String] = ["liters", "thirst", "dirty_illness"]


## Capacity of a water container in litres (0 when `s` is none).
static func capacity(s: ItemStack) -> float:
	return float(s.def.effect.get("liters", 0.0)) if ItemStack.holds_water(s.def) else 0.0


## Fills `s` to its capacity with clean or unboiled water.
static func fill(s: ItemStack, clean: bool) -> void:
	s.liters = capacity(s)
	s.clean = clean


## Takes one drink from `s`: {"thirst", "illness_chance"}, or {} when it is
## empty or not a water container. The last sip may be smaller.
static func drink(s: ItemStack, cfg: Dictionary) -> Dictionary:
	if capacity(s) <= 0.0 or s.liters <= 0.0:
		return {}
	var take := minf(float(cfg.liters), s.liters)
	s.liters = snappedf(s.liters - take, 0.0001)
	var share := take / float(cfg.liters)
	var out := {
		"thirst": float(cfg.thirst) * share,
		"illness_chance": 0.0 if s.clean else float(cfg.dirty_illness),
	}
	if s.liters <= 0.0:
		s.liters = 0.0
		s.clean = false
	return out


## Pours what fits from `from` into `to` (12 §6); returns the litres moved.
static func pour(from: ItemStack, to: ItemStack) -> float:
	var room := capacity(to) - to.liters
	var moved := minf(room, from.liters)
	if moved <= 0.0 or capacity(from) <= 0.0:
		return 0.0
	to.clean = to.clean and from.clean if to.liters > 0.0 else from.clean
	to.liters += moved
	drain(from, moved)
	return moved


## Lets `liters` run out of `s`.
static func drain(s: ItemStack, liters: float) -> void:
	s.liters = maxf(s.liters - liters, 0.0)
	if s.liters <= 0.0:
		s.clean = false
