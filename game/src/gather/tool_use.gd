class_name ToolUse
extends RefCounted
## Tool hits on resource nodes (14 §2): the damage a held tool, or bare
## hands, deals to a node of a tool class and minimum tier, and the
## durability a damaging hit costs under the Tool wear world rule (12 §3:
## at 0 the tool breaks). Numbers: the "gathering" tuning (Q-253).

const KEYS: Array[String] = ["hit_s", "hands", "reach_m", "hit_radius_m", "tired_cycle_mult"]
const HANDS_KEYS: Array[String] = ["swing_s", "hit_s", "stamina", "power"]
## The node class any hand (held tool or not) works on.
const HAND := &"hand"
## The node class bare hands also work on, slowly.
const DIG := &"dig"
## The class of animals: anything that cuts, stabs or hits hurts them.
const HUNT := &"hunt"
## Outcomes of resolve (Q-254).
const MISS := &"miss"
const WRONG := &"wrong"
const HIT := &"hit"
const BROKE := &"broke"

## The Tool wear world rule: durability per damaging hit.
var wear := 1.0
var errors: PackedStringArray = []

var _cfg := {}
var _wear_stack: ItemStack = null
var _wear_debt := 0.0


## Uses the "gathering" tuning `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("gathering: missing %s" % key)
	var hands: Variant = cfg.get("hands", {})
	for key in HANDS_KEYS:
		if not hands is Dictionary or not (hands as Dictionary).has(key):
			errors.append("gathering: hands missing %s" % key)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


## The damage of one hit with `tool` (null: bare hands) on a node of class
## `node_class` that needs tier `min_tier`: 0 for the wrong tool or a tier
## too low.
func power(tool: ItemDef, node_class: StringName, min_tier: int) -> float:
	var hands := float((_cfg.get("hands", {}) as Dictionary).get("power", 0))
	if node_class == HAND:
		return hands
	if node_class == HUNT:
		return tool.tool.power if tool != null and tool.tool != null else 0.0
	if tool == null or tool.tool == null:
		return hands if node_class == DIG and min_tier <= 0 else 0.0
	if not covers(tool.tool.tool_class, node_class) or tool.tool.tier < min_tier:
		return 0.0
	return tool.tool.power


## Whether tools of `tool_class` do the work of `node_class`: their own, and
## what the optional "works_as" of the tuning adds.
func covers(tool_class: StringName, node_class: StringName) -> bool:
	if tool_class == node_class:
		return true
	return String(node_class) in _cfg.get("works_as", {}).get(String(tool_class), [])


## How wide a swing of `tool` sweeps, degrees (0: it only strikes ahead).
func arc_deg(tool: ItemDef) -> float:
	if tool == null or tool.tool == null:
		return 0.0
	return float(_cfg.get("arc_deg", {}).get(String(tool.tool.tool_class), 0.0))


## Charges one damaging hit to the tool stack `s` (null: bare hands); true
## when it broke (durability 0). Fractions of the wear rule add up for the
## same stack.
func wear_hit(s: ItemStack) -> bool:
	if s == null or s.dur < 0:
		return false
	if s != _wear_stack:
		_wear_stack = s
		_wear_debt = 0.0
	_wear_debt += wear
	var cost := floori(_wear_debt)
	_wear_debt -= cost
	s.dur = maxi(s.dur - cost, 0)
	return s.dur == 0


## Resolves a swing's hit on `target` (null: nothing struck) with the held
## stack `s` (null: bare hands): MISS, WRONG (0 damage: nothing struck, no
## wear), HIT (struck with the power from `from`, the hitter's eye; a
## tool used for its class is worn) or BROKE (that wear took it to 0).
func resolve(s: ItemStack, target: ToolTarget, from := Vector3.ZERO) -> StringName:
	if target == null:
		return MISS
	var def: ItemDef = s.def if s != null else null
	var p := power(def, target.tool_class, target.min_tier)
	if p <= 0.0:
		return WRONG
	target.struck.emit(p, from)
	var used := def != null and def.tool != null
	if used and target.tool_class != HUNT:
		used = covers(def.tool.tool_class, target.tool_class)
	return BROKE if used and wear_hit(s) else HIT
