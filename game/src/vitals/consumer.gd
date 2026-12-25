class_name Consumer
extends RefCounted
## Eating, drinking and healing (13 §5, §9, 12 §5, Q-172). Food adds its
## hunger, thirst and health to the vitals and rolls its illness chance; a
## heal item starts the heal effect, or the one it names ("status"); either
## ends the effect it "cures" first; a drink adds thirst and rolls its
## illness chance. A hit starts the illness effect. Which effects play these
## roles comes from the "effects" tuning (illness, heal).

## Something was used up: "food", "heal" or "drink".
signal used(kind: String)

var vitals: Vitals
var effects: StatusEffects

var _cfg := {}


## Uses the "effects" tuning group; false when the roles are missing.
func setup(v: Vitals, fx: StatusEffects, cfg: Dictionary) -> bool:
	vitals = v
	effects = fx
	_cfg = cfg
	return cfg.has("illness") and cfg.has("heal")


## Whether `s` can be consumed at game minute `now_gmin`.
static func can_consume(s: ItemStack, now_gmin: float) -> bool:
	var kind: String = s.def.effect.get("kind", "")
	return kind == "heal" or (kind == "food" and s.fresh_left_gmin(now_gmin) > 0.0)


## Consumes one of `s` at `now_gmin`; the caller removes it. False when
## `s` is neither fresh food nor a heal item.
func consume(s: ItemStack, now_gmin: float) -> bool:
	if not can_consume(s, now_gmin):
		return false
	var e := s.def.effect
	if e.has("cures"):
		effects.remove(str(e.cures))
	if e.get("kind", "") == "heal":
		effects.start(str(e.get("status", _cfg.heal)), now_gmin, vitals.gmin_real_s)
		used.emit("heal")
		return true
	vitals.add("hunger", float(e.get("hunger", 0.0)))
	vitals.add("thirst", float(e.get("thirst", 0.0)))
	vitals.add("health", float(e.get("health", 0.0)))
	_illness_roll(float(e.get("illness_chance", 0.0)), now_gmin)
	used.emit("food")
	return true


## Consumes one item from slot `i` of `inv`; false when nothing happened.
func use_slot(inv: Inventory, i: int, now_gmin: float) -> bool:
	var s: ItemStack = inv.slots[i] if i >= 0 and i < inv.slots.size() else null
	if s == null or not consume(s, now_gmin):
		return false
	inv.remove(i, 1)
	return true


## A drink: adds `thirst` and rolls `illness_chance`.
func drink(thirst: float, illness_chance: float, now_gmin: float) -> void:
	vitals.add("thirst", thirst)
	_illness_roll(illness_chance, now_gmin)
	used.emit("drink")


func _illness_roll(chance: float, now_gmin: float) -> void:
	if chance > 0.0 and effects.roll(chance):
		effects.start(str(_cfg.illness), now_gmin, vitals.gmin_real_s)
