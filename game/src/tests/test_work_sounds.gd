extends TestCase
## Sounds of work (19 §2.3): which event a hit and a landing thing have, that
## a node is heard once, and that all names exist.

const CFG := {
	"wrong": "wrong_tool",
	"hit": {"chop": "chop_fresh"},
	"strike": {"match": "match_strike"},
	"call": {"pipe": "pipe_tone"},
	"impact": {"": "impact_soft", "stone": "impact_stone"}
}


func _work(cfg := CFG) -> WorkSounds:
	var w := WorkSounds.new()
	w.setup(cfg)
	return w


func test_hits() -> void:
	var w := _work()
	check_eq(w.hit_event(&"chop", ToolUse.HIT), "chop_fresh")
	check_eq(w.hit_event(&"chop", ToolUse.WRONG), "wrong_tool")
	check_eq(w.hit_event(&"mine", ToolUse.HIT), "", "no name, no sound")


func test_calls() -> void:
	check_eq(_work().call_event("pipe"), "pipe_tone")
	check_eq(_work({}).call_event("pipe"), "", "no name, no sound")


func test_igniters() -> void:
	check_eq(_work().strike_event("match"), "match_strike")
	check_eq(_work().strike_event("drill"), "", "no name, no sound")
	check_eq(_work({}).strike_event("match"), "")


func test_landings() -> void:
	var w := _work()
	check_eq(w.impact_event("stone"), "impact_stone")
	check_eq(w.impact_event("cloth"), "impact_soft", "the rest")
	check_eq(_work({}).impact_event("stone"), "")


func test_a_node_is_heard_once() -> void:
	var w := _work()
	var b := Button.new()
	w.meet(b)
	w.meet(b)
	check_eq(b.pressed.get_connections().size(), 1)
	b.free()


func test_buildings_and_doors_are_heard() -> void:
	var w := _work()
	var b := BuildSystem.new()
	var leaf := BuildLeaf.new()
	var trough := TroughPanel.new()
	for i in 2:
		w.meet(b)
		w.meet(trough)
		w.meet(leaf)
	check_eq(b.placed.get_connections().size(), 1)
	check_eq(b.fell.get_connections().size(), 1)
	check_eq(trough.stirred.get_connections().size(), 1)
	trough.free()
	check_eq(leaf.moved.get_connections().size(), 1)
	check(not WorkSounds._is_timber(leaf), "made of nothing known")
	leaf.set_meta(Shelter.KIND_META, "timber")
	check(WorkSounds._is_timber(leaf), "wood sounds like wood")
	leaf.free()
	b.free()


func test_a_swing_at_nothing_is_no_hit() -> void:
	_work().on_hit({}, null, ToolUse.MISS)


func test_every_name_is_an_event() -> void:
	var cfg: Dictionary = ContentDB.tuning("audio").get("work", {})
	for key: String in cfg:
		if cfg[key] is float or cfg[key] is int:
			continue
		var names: Array = (
			(cfg[key] as Dictionary).values() if cfg[key] is Dictionary else [cfg[key]]
		)
		for id: String in names:
			check(Audio.has(StringName(id)), "%s: %s" % [key, id])
