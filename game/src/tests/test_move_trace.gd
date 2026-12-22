extends TestCase
## MoveTrace: the log says when a player who asks to move stands still, and
## when the first movement input came.

const DT := 1.0 / 60.0

var _trace: MoveTrace
var _lines: Array[String]


func before_each() -> void:
	_lines = []
	_trace = MoveTrace.new()
	_trace.write = func(line: String) -> void: _lines.append(line)


## Runs `seconds` with movement `wanted`, the body going `speed` m/s from
## `x`; returns where it ends.
func _run(seconds: float, wanted: bool, speed: float, x := 0.0) -> float:
	for i in roundi(seconds / DT):
		x += speed * DT
		_trace.tick(DT, wanted, Vector3(x, 0, 0), func() -> String: return "why")
	return x


func test_a_body_that_does_not_follow_the_input_is_reported_once() -> void:
	_run(3.0, true, 0.0)
	check_eq(_lines.size(), 2, "first input and one stall: %s" % [_lines])
	check(_lines[1].ends_with("why"), "with the reason")
	_run(0.2, true, 3.0)
	check_eq(_lines.size(), 3, "and its end")
	check(_lines[2].begins_with("moving again after 3.0"), _lines[2])


func test_walking_and_standing_say_nothing() -> void:
	var x := _run(2.0, true, 1.0)
	x = _run(2.0, false, 0.0, x)
	_run(0.3, true, 0.0, x)  # shorter than a stall
	_run(1.0, false, 0.0, x)
	check_eq(_lines.size(), 1, "only the first input: %s" % [_lines])


func test_the_first_input_is_timed_from_the_start_and_each_pause() -> void:
	_run(2.0, false, 0.0)
	_run(0.1, true, 1.0)
	check_eq(_lines, ["first input after 2.0 s"] as Array[String], "from the start")
	_trace.arm()
	_run(1.0, false, 0.0)
	_run(0.1, true, 1.0)
	check_eq(_lines.size(), 2, "again after arm()")


func test_the_state_names_what_can_hold_a_body() -> void:
	var motor := PlayerMotor.new()
	tree.root.add_child(motor)
	check(motor.setup(ContentDB.tuning("movement")), "movement tuning")
	var text := MoveTrace.state_of(motor)
	for key: String in ["wish=", "velocity=", "state=GROUNDED", "ui=", "window=", "control="]:
		check(text.contains(key), "%s in %s" % [key, text])
	motor.free()
