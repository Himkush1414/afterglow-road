extends TestCase
## Pushes of the view: how far, back again, and off with the settings.

const CFG := {
	"rate": 14.0,
	"max_deg": 2.0,
	"hit_deg": [-1.0, 0.2, 0.4],
	"miss_deg": [-0.3, 0.4, 0.3],
	"land_from_ms": 3.0,
	"land_deg_per_ms": 0.25
}


func _kick() -> ViewKick:
	var k := ViewKick.new()
	k.setup(CFG)
	return k


## The farthest turn (degrees) and the one after 0.8 s at `fps`.
static func _run(k: ViewKick, fps: float) -> Vector2:
	var far := 0.0
	for i in roundi(0.8 * fps):
		k.advance(1.0 / fps)
		far = maxf(far, rad_to_deg(k.angle.length()))
	return Vector2(far, rad_to_deg(k.angle.length()))


func test_a_push_goes_as_far_as_asked_and_comes_back() -> void:
	for fps: float in [30.0, 60.0, 144.0]:
		var k := _kick()
		k.push(Vector3(-1.0, 0.0, 0.0))
		var r := _run(k, fps)
		check_near(r.x, 1.0, 0.03, "at %d fps" % fps)
		check(r.y < 0.01, "back after 0.8 s: %.4f" % r.y)


func test_many_pushes_stay_within_the_limit() -> void:
	var k := _kick()
	for i in 20:
		k.push(Vector3(-1.0, 0.5, 0.5))
		k.advance(0.02)
	check(rad_to_deg(k.angle.length()) <= 2.0 + 1e-3, "%.2f" % rad_to_deg(k.angle.length()))


func test_a_hit_kicks_more_than_a_miss() -> void:
	var hit := _kick()
	hit.on_swing({"distance": 1.0}, null, ToolUse.HIT)
	var miss := _kick()
	miss.on_swing({}, null, ToolUse.MISS)
	check(_run(hit, 60.0).x > _run(miss, 60.0).x * 1.5)


func test_only_a_real_fall_is_felt() -> void:
	var k := _kick()
	k.on_land(2.5, 0.0)
	check(k.advance(0.05).is_equal_approx(Basis.IDENTITY), "a step down")
	k.on_land(7.0, 0.0)
	check_near(_run(k, 60.0).x, 1.0, 0.03, "a jump")


func test_no_strength_no_motion() -> void:
	var k := _kick()
	k.strength = 0.0
	k.push(Vector3(-1.0, 0.0, 0.0))
	check_eq(k.advance(0.05), Basis.IDENTITY)
	var none := ViewKick.new()
	none.on_land(20.0, 0.0)
	none.on_swing({}, null, ToolUse.MISS)
	check_eq(none.advance(0.05), Basis.IDENTITY, "without numbers")
