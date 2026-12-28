extends TestCase
## SwimStroke: the hands of a swimmer stay in the view, move without a jump
## and mirror each other.

const DT := 1.0 / 60.0


func _swim(s: SwimStroke, seconds: float, speed: float) -> void:
	for i in roundi(seconds / DT):
		s.advance(DT, true, speed)


func test_arms_come_and_go_with_the_water() -> void:
	var s := SwimStroke.new()
	check_eq(s.amount, 0.0)
	_swim(s, 1.0, 1.5)
	check_eq([s.amount, s.stroke], [1.0, 1.0])
	_swim(s, 1.0, 0.0)
	check_eq(s.stroke, 0.0, "treading on the spot")
	for i in 60:
		s.advance(DT, false, 1.5)
	check_eq(s.amount, 0.0)


func test_hands_stay_before_the_eye_and_never_jump() -> void:
	var s := SwimStroke.new()
	_swim(s, 1.0, 2.0)
	var last := s.hand(1.0)
	for i in 240:
		s.advance(DT, true, 2.0)
		var now := s.hand(1.0)
		check(now.origin.z < -0.2 and now.origin.y < -0.1, "in the view: %s" % now.origin)
		check(now.origin.distance_to(last.origin) < 0.06, "step %d" % i)
		check(now.basis.y.dot(last.basis.y) > 0.93, "turn %d" % i)
		last = now


func test_the_left_hand_mirrors_the_right() -> void:
	var s := SwimStroke.new()
	_swim(s, 1.7, 1.2)
	var r := s.hand(1.0)
	var l := s.hand(-1.0)
	check(l.origin.is_equal_approx(r.origin * Vector3(-1, 1, 1)))
	check(is_equal_approx(l.basis.determinant(), 1.0), "a real hand, not a mirrored one")
	check(absf(l.basis.z.y - r.basis.z.y) < 0.001, "both palms look down alike")
