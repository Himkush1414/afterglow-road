extends TestCase
## HitChips: a burst off the struck surface when the tool works on it.

const CFG := {
	"amount": 9,
	"life_s": 0.8,
	"size_m": 0.04,
	"speed_ms": 3.0,
	"colours": {"chop": [0.8, 0.6, 0.4]}
}
const AT := {"point": Vector3(3, 1, -2), "normal": Vector3.BACK}

var _chips: HitChips
var _target: ToolTarget


func before_each() -> void:
	_chips = HitChips.new()
	tree.root.add_child(_chips)
	check(_chips.setup(CFG), "setup")
	_target = ToolTarget.new()
	_target.tool_class = &"chop"


func after_each() -> void:
	_chips.free()
	_target.free()


func test_a_hit_throws_chips_off_the_surface() -> void:
	check(not _chips.emitting, "none before a hit")
	_chips.burst(AT, _target, ToolUse.HIT)
	check(_chips.emitting, "a burst")
	check_eq(_chips.direction, Vector3.BACK, "away from the surface")
	check_near(_chips.global_position.distance_to(AT.point), HitChips.OFF_M, 1e-5, "at the point")
	check_eq(_chips.color, Color(0.8, 0.6, 0.4), "in the colour of the class")


func test_no_chips_without_a_working_hit() -> void:
	_chips.burst(AT, _target, ToolUse.WRONG)
	_chips.burst(AT, null, ToolUse.MISS)
	_chips.burst({}, _target, ToolUse.HIT)
	_target.tool_class = &"dig"
	_chips.burst(AT, _target, ToolUse.HIT)
	check(not _chips.emitting, "wrong tool, nothing hit, no point, no colour")


func test_missing_numbers_are_refused() -> void:
	var bare := HitChips.new()
	check(not bare.setup({}), "no numbers")
	bare.free()
