extends TestCase
## ToolView: a swing's key poses, and the working edge on the struck point.

const CFG := {
	"contact_max_m": 1.2,
	"rest": {"at": [0.25, -0.25, -0.4], "handle": [0, 1, -0.4], "edge": [-0.4, 0, -1]},
	"draw": {"at": [0.3, -0.15, -0.5], "handle": [0.3, 1, 0], "edge": [-0.5, 0.3, -1]},
	"strike": {"at": [0.2, -0.2, -0.6], "handle": [-0.6, 0.4, -0.6], "edge": [-0.5, -0.3, -0.8]},
}
const EDGE := Vector3(0.14, 0.36, 0.0)

var _view: ToolView


func before_each() -> void:
	_view = ToolView.new()
	check(_view.setup(CFG), ", ".join(_view.errors))
	_view.edge = EDGE


func test_missing_numbers_are_refused() -> void:
	var v := ToolView.new()
	check(not v.setup({"contact_max_m": 1.0, "rest": {}}), "poses missing")
	check(not v.errors.is_empty(), "says what")


func test_the_edge_meets_the_struck_point_at_the_hit() -> void:
	for d: float in [0.7, 0.9, 1.2]:
		var at := Vector3(0.02, -0.03, -d)
		at = at.limit_length(1.2)
		var edge := _view.grip(Vector2(0.0, 1.0), at) * EDGE
		check(edge.distance_to(at) < 1e-4, "%.1f m: %s" % [d, edge])


func test_a_far_point_is_met_on_its_line_of_sight() -> void:
	var at := Vector3(0.1, -0.2, -2.0)
	var edge := _view.grip(Vector2(0.0, 1.0), at) * EDGE
	check(edge.normalized().distance_to(at.normalized()) < 1e-4, "covers the point")
	check_near(edge.length(), 1.2, 1e-4, "no farther than contact_max_m")


func test_rest_and_a_miss_ignore_the_point() -> void:
	var rest := _view.grip(Vector2.ZERO)
	check(rest.origin.distance_to(Vector3(0.25, -0.25, -0.4)) < 1e-5, "rest pose")
	check(_view.grip(Vector2.ZERO, Vector3(0, 0, -0.5)).is_equal_approx(rest), "same near a wall")
	var miss := _view.grip(Vector2(0.0, 1.0))
	check(miss.origin.distance_to(Vector3(0.2, -0.2, -0.6)) < 1e-5, "full strike with no contact")


func test_a_miss_swings_on_to_the_follow_pose() -> void:
	var strike := _view.grip(Vector2(0.0, 1.0))
	check(_view.grip(Vector2(0.0, 2.0)).is_equal_approx(strike), "none given: stays")
	var v := ToolView.new()
	var cfg := CFG.duplicate()
	cfg.follow = {"at": [0.0, -0.4, -0.5], "handle": [-1, -0.2, -0.6], "edge": [0, -1, 0]}
	check(v.setup(cfg), ", ".join(v.errors))
	check(v.grip(Vector2(0.0, 1.0)).is_equal_approx(strike), "the strike itself is the same")
	var past := v.grip(Vector2(0.0, 2.0)).origin
	check(past.distance_to(Vector3(0.0, -0.4, -0.5)) < 1e-5, "ends there")


func test_a_class_has_its_own_swing() -> void:
	var v := ToolView.new()
	var cfg := CFG.duplicate()
	cfg.support_m = 0.13
	var up := {"at": [0.1, 0.1, -0.4], "handle": [0, 1, 0], "edge": [0, 0, -1]}
	cfg.classes = {"cut": {"draw": up, "support_m": 0.0, "arc": [0.0, 0.1, 0.0]}}
	check(v.setup(cfg), ", ".join(v.errors))
	var rest := v.grip(Vector2.ZERO)
	var half := v.grip(Vector2(0.0, 0.5)).origin
	check(v.has_support(), "both hands")
	v.choose(&"cut")
	check(not v.has_support(), "one hand")
	check(v.grip(Vector2.ZERO).is_equal_approx(rest), "what it leaves out is as for the others")
	check(v.grip(Vector2(1.0, 0.0)).origin.distance_to(Vector3(0.1, 0.1, -0.4)) < 1e-5, "its draw")
	check_near(v.grip(Vector2(0.0, 0.5)).origin.y - half.y, 0.1, 1e-5, "over its arc")
	v.choose(&"mine")
	check(v.has_support(), "a class without its own")
	check(not v.is_left(&"cut") and not v.is_left(&"mine"), "held in the right hand")
	cfg.classes = {"bow": {"left": true}}
	check(v.setup(cfg) and v.is_left(&"bow"), "a bow in the left one")
	cfg.classes = {"dig": {"shaft_m": 0.6}}
	check(v.setup(cfg), ", ".join(v.errors))
	v.choose(&"dig")
	var bar := v.grip(Vector2.ZERO)
	var shaft := v.support(bar)
	check(shaft.origin.distance_to(bar * Vector3(0.6, 0.0, 0.0)) < 1e-5, "on the shaft")
	check(shaft.basis.y.is_equal_approx(bar.basis.x), "closed around it")
	check_near(shaft.basis.determinant(), 1.0, 1e-4, "not mirrored")
	cfg.classes = {"cut": {"draw": {"at": [0, 0, 0]}}}
	check(not ToolView.new().setup(cfg), "half a pose is refused")


func test_the_working_edge_is_the_far_side_of_the_head() -> void:
	var item := Node3D.new()
	var head := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.2, 0.1, 0.04)
	head.mesh = box
	head.position = Vector3(0.05, 0.5, 0.0)
	item.add_child(head)
	var grip := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 0.0))
	check(ToolView.edge_of(item, grip).distance_to(Vector3(0.15, 0.4, 0.0)) < 1e-5, "from the grip")
	item.free()


func test_the_other_hand_is_down_the_handle() -> void:
	check(not _view.has_support(), "without the number one hand holds the tool")
	var two := ToolView.new()
	var cfg := CFG.duplicate()
	cfg.support_m = 0.13
	check(two.setup(cfg) and two.has_support(), "with it both do")
	var grip := two.grip(Vector2(1.0, 0.0))
	var other := two.support(grip)
	check((grip.affine_inverse() * other.origin).distance_to(Vector3(0, -0.13, 0)) < 1e-5, "below")
	check(other.basis.is_equal_approx(grip.basis), "turned the same")


## The fingers of a hand point away from its elbow, as far as the handle lets
## them, whatever the swing does.
func test_a_hand_closes_from_the_side_of_its_forearm() -> void:
	var hand := Transform3D(Basis.from_euler(Vector3(0.0, 2.0, PI / 2.0)), Vector3.ZERO)
	for motion: Vector2 in [Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0)]:
		for side: float in [1.0, -1.0]:
			var elbow := ToolView.ELBOW * Vector3(side, 1.0, 1.0)
			var grip := _view.grip(motion)
			var turn := ToolView.hand_turn(grip, hand, elbow)
			var fingers := (grip.basis * Basis(Vector3.UP, turn) * hand.basis).y
			var way := (grip.origin - elbow).slide(grip.basis.y)
			check(fingers.angle_to(way) < 1e-3, "at %s, elbow %s" % [motion, elbow])


func test_a_blade_goes_back_the_other_way() -> void:
	var v := ToolView.new()
	var cfg := CFG.duplicate()
	var left := {"at": [-0.2, -0.1, -0.4], "handle": [-1, 1, 0], "edge": [0, 0, -1]}
	var right := {"at": [0.4, -0.3, -0.4], "handle": [1, 0, -0.4], "edge": [0, -1, 0]}
	cfg.classes = {"slash": {"back": {"draw": left, "strike": right, "follow": right}}}
	check(v.setup(cfg), ", ".join(v.errors))
	v.choose(&"slash")
	var rest := v.grip(Vector2.ZERO)
	var ahead := v.grip(Vector2(1.0, 0.0))
	v.choose(&"slash", true)
	check(v.grip(Vector2.ZERO).is_equal_approx(rest), "from the same rest, so nothing jumps")
	check(v.grip(Vector2(1.0, 0.0)).origin.x < -0.1 and ahead.origin.x > 0.1, "the other side")
	v.choose(&"mine", true)
	check(v.grip(Vector2(1.0, 0.0)).is_equal_approx(ahead), "a class without one keeps its stroke")


func test_it_comes_back_the_short_way() -> void:
	var v := ToolView.new()
	var cfg := CFG.duplicate()
	cfg.follow = {"at": [-0.3, -0.4, -0.5], "handle": [-1, -0.2, -0.6], "edge": [0, -1, 0]}
	check(v.setup(cfg), ", ".join(v.errors))
	var far := v.grip(Vector2(0.0, 2.0))
	check(v.grip(Vector2(0.0, 2.0), Vector3.INF, 2.0).is_equal_approx(far), "starts where it was")
	check(
		v.grip(Vector2.ZERO, Vector3.INF, 2.0).is_equal_approx(v.grip(Vector2.ZERO)), "ends at rest"
	)
	var half := v.grip(Vector2(0.0, 1.0), Vector3.INF, 2.0).origin
	var mid := (far.origin + v.grip(Vector2.ZERO).origin) * 0.5
	check(half.distance_to(mid) < 1e-4, "in a straight line")
