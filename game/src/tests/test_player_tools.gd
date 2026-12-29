extends TestCase
## The player's tool swings (14 §2, Q-254): the wrong tool clacks, says what
## the target needs and hints once (T-14-2 player part); a broken tool
## leaves its slot or the hands; a held swing hits a target in front of the
## eye and pays stamina (needs body scenes in the content).

var _p: Player
var _messages: Array[String] = []
var _clacks := 0
var _axe := _tool(&"axe", &"chop", 1, 10.0, 120)
var _pick := _tool(&"pick", &"mine", 1, 12.0, 100)


static func _tool(id: StringName, cls: StringName, tier: int, power: float, dur: int) -> ItemDef:
	var d := ItemDef.new()
	d.id = id
	d.name_key = "item." + id
	d.stack = 1
	d.tool = ItemDef.Tool.new()
	d.tool.tool_class = cls
	d.tool.tier = tier
	d.tool.power = power
	d.tool.durability = dur
	d.tool.swing_s = 1.0
	d.tool.stamina = 4.0
	return d


func _cfg() -> Dictionary:
	return {
		"hit_s": {"chop": 0.45, "mine": 0.5},
		"hands": {"swing_s": 1.0, "hit_s": 0.5, "stamina": 2, "power": 6},
		"reach_m": 2.5,
		"hit_radius_m": 0.15,
		"tired_cycle_mult": 2.0
	}


func before_each() -> void:
	_p = Player.new()
	_p.reads_input = false
	check(_p.inventory.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), "inventory")
	check(_p.tools.setup(_cfg()), ", ".join(_p.tools.errors))
	_messages.clear()
	_clacks = 0
	_p.message.connect(func(key: String, _a: Dictionary) -> void: _messages.append(key))
	_p.tools.wrong_tool.connect(func() -> void: _clacks += 1)


func after_each() -> void:
	if is_instance_valid(_p):
		_p.free()


func _target(cls: StringName, tier: int) -> ToolTarget:
	var t := ToolTarget.new()
	t.tool_class = cls
	t.min_tier = tier
	return t


## T-14-2: a stone axe on a boulder: 0 damage, the wrong-tool clack,
## durability unchanged; the hint only the first time.
func test_t_14_2_wrong_tool_clacks_and_hints_once() -> void:
	var boulder := _target(&"mine", 0)
	var hits: Array[float] = []
	boulder.struck.connect(func(p: float, _from: Vector3) -> void: hits.append(p))
	_p.held_stack = ItemStack.of(_axe, 1)
	check_eq(_p.tools.strike(boulder), ToolUse.WRONG)
	check_eq(_p.tools.strike(boulder), ToolUse.WRONG)
	check(hits.is_empty(), "no damage")
	check_eq(_clacks, 2, "a clack each time")
	check_eq(_p.held_stack.dur, 120, "durability unchanged")
	var want: Array[String] = ["msg.wrong_tool", "hint.wrong_tool", "msg.wrong_tool"]
	check_eq(_messages, want, "what it needs each time, the hint once")
	boulder.free()


func test_a_broken_tool_leaves_its_slot() -> void:
	var rock := _target(&"mine", 1)
	var s := ItemStack.of(_pick, 1)
	s.dur = 1
	_p.inventory.slots[0] = s
	_p.held_stack = s
	_p.held_slot = 0
	check_eq(_p.tools.strike(rock), ToolUse.BROKE)
	check(_p.inventory.slots[0] == null, "gone from the belt")
	check_eq(_messages, ["msg.tool_broke"] as Array[String])
	rock.free()


func test_a_broken_tool_leaves_the_hands() -> void:
	var rock := _target(&"mine", 1)
	var s := ItemStack.of(_pick, 1)
	s.dur = 1
	_p.held_stack = s
	_p.held_slot = -1
	check_eq(_p.tools.strike(rock), ToolUse.BROKE)
	check(_p.held_stack == null, "the hands are empty")
	rock.free()


func test_primary_swings_only_what_swings() -> void:
	check(_p.tools.press(), "bare hands swing")
	check(not _p.tools.press(), "not while a swing is under way")
	_p.tools.cancel()
	var berry := ItemDef.new()
	berry.id = &"berry"
	_p.held_stack = ItemStack.of(berry, 1)
	check(not _p.tools.press(), "a non-tool does not swing")


## A full swing through Primary: a pick held, a mining target in front of
## the eye; the hit strikes it with the pick's power and the swing paid
## its stamina; let go, it is the only swing.
func test_a_held_swing_hits_the_target_in_front() -> void:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return
	var root := Node3D.new()
	tree.root.add_child(root)
	root.add_child(_p)
	check(_p.setup(Appearance.default_of(cust), cust), ", ".join(_p.errors))
	check(_p.tools.setup(_cfg()), "test numbers")
	var rock := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 10.0, 1.0)  # large: the body settles and may fall meanwhile
	shape.shape = box
	rock.add_child(shape)
	var t := _target(&"mine", 1)
	rock.add_child(t)
	root.add_child(rock)
	await tree.physics_frame
	var eye := _p.cam.global_position
	rock.global_position = eye - _p.cam.global_basis.z * 1.5
	var hits: Array[float] = []
	t.struck.connect(func(p: float, _from: Vector3) -> void: hits.append(p))
	_p.held_stack = ItemStack.of(_pick, 1)
	var before := _p.stamina.value
	_p.reads_input = true  # intents reach the player
	_p._on_intent(&"primary", &"press")  # nothing to eat or drink: a swing
	check(_p.tools.swing.busy(), "swinging")
	check_near(_p.stamina.value, before - 4.0, 1e-6, "the swing paid its stamina at once")
	_p._on_intent(&"primary", &"release")
	for i in 90:
		await tree.physics_frame
		if not hits.is_empty():
			break
	check_eq(hits, [12.0] as Array[float], "struck once with the pick's power")
	check_eq(_p.held_stack.dur, 99, "worn")
	check(_p.tools.in_reach, "the reticle can say a swing reaches")
	check(_p.tools.target_info().is_empty(), "a target without life has none to show")
	t.about = func() -> Dictionary: return {"name_key": "a", "left": 0.5}
	await tree.physics_frame
	await tree.physics_frame
	check_eq(_p.tools.target_info(), {"name_key": "a", "left": 0.5}, "its name and life")
	t.min_tier = 9
	await tree.physics_frame
	await tree.physics_frame
	check(not _p.tools.in_reach, "not for a target the tool does not work on")
	check(_p.tools.target_info().is_empty(), "nor its life")
	root.free()


func test_a_thing_that_does_not_swing_has_its_own_place() -> void:
	var rest := {"at": [0.2, -0.2, -0.5], "handle": [0, 1, 0], "edge": [0, 0, -1]}
	var low := {"at": [0.3, -0.4, -0.5], "handle": [-1, 0, 0], "edge": [0, 1, 0]}
	var cfg := {"contact_max_m": 1.0, "rest": rest, "draw": rest, "strike": rest}
	cfg.classes = {"pail": {"rest": low, "support_m": 0.0}}
	check(_p.tools.view.setup(cfg), ", ".join(_p.tools.view.errors))
	check(_p.tools.view.has_own(&"pail"), "by its id")
	check(not _p.tools.view.has_own(&"axe") and not _p.tools.view.has_own(&""), "others not")
	var pail := ItemDef.new()
	pail.id = &"pail"
	pail.stack = 1
	_p.held_stack = ItemStack.of(pail, 1)
	_p.tools.view.choose(_p.tools._view_name())
	var at := _p.tools.view.grip(Vector2.ZERO)
	check(at.origin.distance_to(Vector3(0.3, -0.4, -0.5)) < 1e-5, "held low")
	check(not _p.tools.view.has_support(), "in one hand")


func test_a_tool_at_work_can_have_poses_of_its_own() -> void:
	var rest := {"at": [0.2, -0.2, -0.5], "handle": [0, 1, 0], "edge": [0, 0, -1]}
	var cfg := {"contact_max_m": 1.0, "rest": rest, "draw": rest, "strike": rest}
	cfg.classes = {"mine": {}, "pick": {}}
	check(_p.tools.view.setup(cfg), ", ".join(_p.tools.view.errors))
	_p.held_stack = ItemStack.of(_pick, 1)
	check_eq(_p.tools._view_name(), &"pick", "its own before those of its class")
	var other := _tool(&"other", &"mine", 1, 12.0, 100)
	_p.held_stack = ItemStack.of(other, 1)
	check_eq(_p.tools._view_name(), &"mine", "else those of its class")
