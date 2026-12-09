extends TestCase
## Death timing (13 §7): collapse, then the fade signal, then the return.

var _d: DeathSession
var _events: Array = []


func before_each() -> void:
	_d = DeathSession.new()
	check(_d.setup(ContentDB.tuning("death")), ", ".join(_d.rules.errors))
	_events.clear()
	_d.fading.connect(func(s: float) -> void: _events.append(["fade", s]))
	_d.returned.connect(func() -> void: _events.append(["return"]))


func test_collapse_fade_return() -> void:
	var collapse := _d.rules.collapse_s()
	var fade := _d.rules.fade_s()
	check(_d.begin(), "started")
	check(not _d.begin(), "one at a time")
	_d.tick(collapse - 0.01)
	check_eq(_events, [], "still collapsing")
	_d.tick(0.02)
	check_eq(_events.size(), 1, "fading")
	check_near(float(_events[0][1]), fade, 1e-6, "for the fade time")
	_d.tick(fade)
	check_eq(_events[-1], ["return"], "returned")
	check(not _d.active(), "over")
	check(_d.begin(), "can die again")
