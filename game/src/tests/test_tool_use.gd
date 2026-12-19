extends TestCase
## Tool hits (14 §2, Q-253): damage by tool class and tier, bare hands on
## hand and dig nodes, durability per damaging hit under the wear rule, and
## a tool that breaks at 0.

var _use: ToolUse
var _axe := _tool(&"axe", &"chop", 1, 10.0, 120)
var _pick := _tool(&"pick", &"mine", 1, 12.0, 100)
var _iron_pick := _tool(&"iron_pick", &"mine", 2, 30.0, 300)
var _rock := ItemDef.new()


static func _tool(id: StringName, cls: StringName, tier: int, power: float, dur: int) -> ItemDef:
	var d := ItemDef.new()
	d.id = id
	d.stack = 1
	d.tool = ItemDef.Tool.new()
	d.tool.tool_class = cls
	d.tool.tier = tier
	d.tool.power = power
	d.tool.durability = dur
	d.tool.swing_s = 1.0
	d.tool.stamina = 4.0
	return d


func before_each() -> void:
	_use = ToolUse.new()
	var cfg := {
		"hit_s": {"chop": 0.45, "mine": 0.5},
		"hands": {"swing_s": 1.0, "hit_s": 0.5, "stamina": 2, "power": 6},
		"reach_m": 2.5,
		"hit_radius_m": 0.15,
		"tired_cycle_mult": 2.0
	}
	check(_use.setup(cfg), ", ".join(_use.errors))
	_rock.id = &"rock"
	_rock.stack = 10


func test_setup_needs_every_key() -> void:
	var u := ToolUse.new()
	check(not u.setup({"hit_s": {}, "hands": {"power": 6}}), "keys missing")
	check(u.errors.size() == 6, "each missing key listed: %s" % ", ".join(u.errors))


func test_power_by_class_and_tier() -> void:
	check_eq(_use.power(_pick, &"mine", 1), 12.0, "matching class and tier")
	check_eq(_use.power(_iron_pick, &"mine", 2), 30.0, "tier 2 node, tier 2 pick")
	check_eq(_use.power(_pick, &"mine", 2), 0.0, "tier too low")
	check_eq(_use.power(_axe, &"chop", 0), 10.0, "axe on a chop node")
	check_eq(_use.power(_rock, &"mine", 0), 0.0, "an item that is no tool")


func test_bare_hands() -> void:
	check_eq(_use.power(null, &"hand", 0), 6.0, "hand node")
	check_eq(_use.power(_pick, &"hand", 0), 6.0, "hand node, a tool held: hands")
	check_eq(_use.power(null, &"dig", 0), 6.0, "dig node with nothing held")
	check_eq(_use.power(_rock, &"dig", 0), 6.0, "dig node holding a non-tool")
	check_eq(_use.power(null, &"dig", 1), 0.0, "a dig node that needs a tool tier")
	check_eq(_use.power(null, &"mine", 0), 0.0, "no mining by hand")


## T-14-2 (rule part): a stone axe on a boulder does 0 damage, so no
## durability is charged. The sound is the swing's (next step).
func test_wrong_tool_deals_nothing_and_keeps_durability() -> void:
	var s := ItemStack.of(_axe, 1)
	var dmg := _use.power(_axe, &"mine", 0)
	check_eq(dmg, 0.0, "axe on a mining node")
	if dmg > 0.0:
		_use.wear_hit(s)
	check_eq(s.dur, 120, "durability unchanged")


func test_each_damaging_hit_costs_the_wear_rule() -> void:
	var s := ItemStack.of(_pick, 1)
	check(not _use.wear_hit(s), "not broken")
	check_eq(s.dur, 99, "wear 1: one point")
	_use.wear = 0.5
	_use.wear_hit(s)
	check_eq(s.dur, 99, "half a point carried")
	_use.wear_hit(s)
	check_eq(s.dur, 98, "the second half")
	_use.wear = 2.0
	_use.wear_hit(s)
	check_eq(s.dur, 96, "wear 2: two points")


func test_the_carried_fraction_belongs_to_one_stack() -> void:
	_use.wear = 0.5
	var a := ItemStack.of(_pick, 1)
	var b := ItemStack.of(_pick, 1)
	_use.wear_hit(a)
	_use.wear_hit(b)
	check_eq([a.dur, b.dur], [100, 100], "half on a, then half on b: none taken")


func test_breaks_at_zero() -> void:
	var s := ItemStack.of(_pick, 1)
	s.dur = 1
	check(_use.wear_hit(s), "broken")
	check_eq(s.dur, 0)
	check(not _use.wear_hit(ItemStack.of(_rock, 1)), "no durability: never breaks")
	check(not _use.wear_hit(null), "bare hands")
