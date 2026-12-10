class_name Shiver
extends SkeletonModifier3D
## Arm shiver (10 §2 rule 9, §5 additive layer; Q-183): after the animation,
## each arm bone (upper arm, forearm, hand, both sides) turns in its own
## space by a small noise angle of up to `max_deg` × `amount` about each
## axis, at about `hz`. Amount 0 leaves the pose untouched.

var amount := 0.0
var max_deg := 0.0
var hz := 0.0

var _bones: Array[int] = []
var _t := 0.0


## Finds the arm bones; returns how many were found.
func setup() -> int:
	_bones.clear()
	var skel := get_skeleton()
	if skel == null:
		return 0
	for bone_name in PlayerHands.LEFT_ARM + PlayerHands.RIGHT_ARM:
		var i := skel.find_bone(bone_name)
		if i >= 0:
			_bones.append(i)
	return _bones.size()


## The noise turn (radians per axis, each within ±1 × the limit) of the
## `k`-th bone at time `t_s`: two sines per axis with fixed phases.
static func noise(t_s: float, k: int, rate_hz: float) -> Vector3:
	var p := TAU * rate_hz * t_s
	var out := Vector3.ZERO
	for a in 3:
		var ph := float(k * 3 + a) * 1.7
		out[a] = 0.6 * sin(p + ph) + 0.4 * sin(2.3 * p + 0.9 * ph)
	return out


func _process_modification_with_delta(delta: float) -> void:
	_t += delta
	var skel := get_skeleton()
	if skel == null or amount <= 0.0:
		return
	var limit := deg_to_rad(max_deg) * amount
	for k in _bones.size():
		var b := _bones[k]
		var turn := Quaternion.from_euler(noise(_t, k, hz) * limit)
		skel.set_bone_pose_rotation(b, skel.get_bone_pose_rotation(b) * turn)
