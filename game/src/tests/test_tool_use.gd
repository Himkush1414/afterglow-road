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


func _target(cls: StringName, tier: int) -> ToolTarget:
	var t := ToolTarget.new()
	t.tool_class = cls
	t.min_tier = tier
	return t


func test_a_target_is_found_from_its_collider() -> void:
	var body := StaticBody3D.new()
	var t := _target(&"mine", 1)
	body.add_child(t)
	tree.root.add_child(body)
	check_eq(ToolTarget.of(body), t, "found")
	var other := StaticBody3D.new()
	check(ToolTarget.of(other) == null, "a body without one")
	other.free()
	check(ToolTarget.of(null) == null, "nothing")
	body.remove_child(t)
	check(ToolTarget.of(body) == null, "gone with the component")
	t.free()
	body.free()


## T-14-2: a stone axe on a boulder (mine, tier 0) does 0 damage (the
## wrong-tool outcome) and its durability is unchanged.
func test_t_14_2_axe_on_a_boulder() -> void:
	var boulder := _target(&"mine", 0)
	var got: Array[float] = []
	boulder.struck.connect(func(p: float, _from: Vector3) -> void: got.append(p))
	var axe := ItemStack.of(_axe, 1)
	check_eq(_use.resolve(axe, boulder), ToolUse.WRONG, "wrong tool")
	check(got.is_empty(), "no damage")
	check_eq(axe.dur, 120, "durability unchanged")
	boulder.free()


func test_resolve_hit_miss_and_break() -> void:
	var rock := _target(&"mine", 1)
	var got: Array[float] = []
	rock.struck.connect(func(p: float, _from: Vector3) -> void: got.append(p))
	var pick := ItemStack.of(_pick, 1)
	check_eq(_use.resolve(pick, null), ToolUse.MISS, "nothing hit")
	check_eq(pick.dur, 100, "a miss costs no durability")
	check_eq(_use.resolve(pick, rock), ToolUse.HIT, "hit")
	check_eq(got, [12.0] as Array[float], "struck with the pick's power")
	check_eq(pick.dur, 99, "worn")
	pick.dur = 1
	check_eq(_use.resolve(pick, rock), ToolUse.BROKE, "broke")
	rock.free()


func test_hands_and_hand_targets_wear_nothing() -> void:
	var pile := _target(&"hand", 0)
	var got: Array[float] = []
	pile.struck.connect(func(p: float, _from: Vector3) -> void: got.append(p))
	check_eq(_use.resolve(null, pile), ToolUse.HIT, "bare hands")
	var pick := ItemStack.of(_pick, 1)
	check_eq(_use.resolve(pick, pile), ToolUse.HIT, "a pick held on a hand target")
	check_eq(got, [6.0, 6.0] as Array[float], "hands power both times")
	check_eq(pick.dur, 100, "the pick was not used")
	pile.free()


func test_a_strike_carries_the_hitter_position() -> void:
	var rock := _target(&"mine", 1)
	var at: Array[Vector3] = []
	rock.struck.connect(func(_p: float, from: Vector3) -> void: at.append(from))
	_use.resolve(ItemStack.of(_pick, 1), rock, Vector3(4, 5, 6))
	check_eq(at, [Vector3(4, 5, 6)] as Array[Vector3])
	rock.free()


func test_a_class_may_do_the_work_of_another() -> void:
	var sword := _tool(&"sword", &"slash", 2, 30.0, 200)
	check_eq(_use.power(sword, &"cut", 1), 0.0, "not without the data")
	check_eq(_use.arc_deg(sword), 0.0, "no sweep either")
	var cfg: Dictionary = _use._cfg.duplicate()
	cfg.merge({"works_as": {"slash": ["cut"]}, "arc_deg": {"slash": 70.0}})
	check(_use.setup(cfg), ", ".join(_use.errors))
	check_eq(_use.power(sword, &"cut", 1), 30.0, "cuts reeds")
	check_eq(_use.power(sword, &"chop", 1), 0.0, "fells no tree")
	check_eq(_use.arc_deg(sword), 70.0, "sweeps")
	check_eq(_use.arc_deg(null), 0.0, "hands do not")


func test_hunting_wears_the_weapon() -> void:
	var animal := _target(ToolUse.HUNT, 0)
	var axe := ItemStack.of(_axe, 1)
	check_eq(_use.resolve(axe, animal), ToolUse.HIT)
	check_eq(axe.dur, 119, "one point a hit")
	animal.free()
