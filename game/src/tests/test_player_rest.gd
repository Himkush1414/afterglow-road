extends TestCase
## Resting: hold to sit, hold again to lie down, every way to get up.

const CFG := {
	"hold_s": 0.4,
	"sit_eye_m": 0.8,
	"lie_eye_m": 0.35,
	"eye_ms": 1.0,
	"lie_pitch_deg": 60,
	"lie_pitch_s": 2.0
}

var _cam: PlayerCamera
var _rest: PlayerRest


func before_each() -> void:
	_cam = PlayerCamera.new()
	_rest = PlayerRest.new()
	_rest.setup(_cam, CFG)


func after_each() -> void:
	_cam.free()


## Holds the action for `s` seconds, then lets go.
func _hold(s: float) -> void:
	for i in ceili(s * 60.0):
		_rest.update(true, false, true, 1.0 / 60.0)
	_rest.update(false, false, true, 1.0 / 60.0)


func test_hold_sits_and_hold_again_lies_down() -> void:
	_hold(0.1)
	check(not _rest.resting(), "a tap does not sit")
	_hold(2.0)
	check_eq(_rest.pose, PlayerRest.Pose.SIT, "one long hold only sits")
	check_eq(_cam.rest_eye_m, 0.8)
	_hold(0.5)
	check_eq(_rest.pose, PlayerRest.Pose.LIE)
	check_eq(_cam.rest_eye_m, 0.35)
	_hold(0.5)
	check_eq(_rest.pose, PlayerRest.Pose.LIE, "there is no lower")


func test_every_way_to_get_up() -> void:
	_hold(0.5)
	_hold(0.1)
	check(not _rest.resting(), "a tap gets up")
	check_eq(_cam.rest_eye_m, 0.0)
	_hold(0.5)
	check(not _rest.update(false, true, true, 0.02), "moving gets up")
	_hold(0.5)
	check(not _rest.update(false, false, false, 0.02), "so does losing the ground")
	_rest.update(true, true, true, 1.0)
	check(not _rest.resting(), "no sitting down while walking")


func test_without_tuning_there_is_no_resting() -> void:
	_rest.setup(_cam, {})
	_hold(1.0)
	check(not _rest.resting())
