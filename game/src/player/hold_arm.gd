class_name HoldArm
extends SkeletonModifier3D
## Keeps a hand in the view while it holds something (Q-281): after
## the animation and the chest's share of the pitch, the arm is solved (two
## bones, elbow down, out and back) so that the hand reaches `target`, and
## the hand turns with the rest of the view pitch. A target out of reach
## moves the shoulder (the first-person view draws no arm). `amount` 0..1
## blends from the animated pose. Everything is in skeleton space, so no world position
## enters the maths.

const BONES: Array[String] = ["UpperArm", "LowerArm", "Hand"]
## Elbow direction of the right arm from the shoulder: bodies face +Z, the
## right arm is at -X. The left arm's is mirrored.
const ELBOW := Vector3(-0.4, -1.0, -0.5)
const MIN_BEND_M := 0.001

var amount := 0.0
## Where the hand's bone goes, skeleton space.
var target := Vector3.ZERO
## Radians the hand turns up with the view, beyond the chest's share.
var pitch := 0.0
## The hand's whole rotation in skeleton space instead of `pitch` (a swing
## tool, ToolView); only while `turn_set`.
var turn := Quaternion.IDENTITY
var turn_set := false
## Moves the shoulder and the elbow with the view (skeleton space): while the
## view looks down, an upright body has both in front of the eye.
var lean := Transform3D.IDENTITY
## 0..1: how far the shoulder goes along while the hand reaches for something
## (PlayerHands solves that arm from where the shoulder is then).
var reach := 0.0

var _bones: Array[int] = []
var _elbow := ELBOW


## Works on the "Right" or "Left" arm; false when the skeleton lacks a bone.
func setup(side := "Right") -> bool:
	_bones.clear()
	_elbow = ELBOW if side == "Right" else ELBOW * Vector3(-1.0, 1.0, 1.0)
	for bone in BONES:
		_bones.append(get_skeleton().find_bone(side + bone))
	return not -1 in _bones


func _process_modification_with_delta(_delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or _bones.is_empty() or -1 in _bones:
		return
	var rest := _at(skel, 0)
	if amount <= 0.0:
		if reach > 0.0:
			_move_shoulder(skel, (lean * rest - rest) * reach)
		return
	var shoulder := rest.lerp(lean * rest, amount)
	var hand := _at(skel, 2)
	var turned := (
		Quaternion(Vector3.RIGHT, -pitch * amount)
		* skel.get_bone_global_pose(_bones[2]).basis.get_rotation_quaternion()
	)
	if turn_set:
		turned = skel.get_bone_global_pose(_bones[2]).basis.get_rotation_quaternion()
		turned = turned.slerp(turn, amount)
	var goal := hand.lerp(target, amount)
	var upper := rest.distance_to(_at(skel, 1))
	var lower := _at(skel, 1).distance_to(hand)
	var shift := goal - reachable(shoulder, goal, upper, lower)
	_move_shoulder(skel, shoulder - rest + shift)
	var elbow := _elbow.lerp(lean.basis * _elbow, amount)
	_aim(skel, 0, 1, shift + elbow_of(shoulder, goal - shift, upper, lower, elbow))
	_aim(skel, 1, 2, goal)
	_set_rotation(skel, 2, turned)


## `to`, or the point nearest to it that an arm with bone lengths `upper`
## and `lower` reaches from `shoulder`.
static func reachable(shoulder: Vector3, to: Vector3, upper: float, lower: float) -> Vector3:
	var way := to - shoulder
	var d := clampf(way.length(), absf(upper - lower) + MIN_BEND_M, upper + lower - MIN_BEND_M)
	return shoulder + (way.normalized() if way.length() > MIN_BEND_M else Vector3.BACK) * d


## Where the elbow goes when the hand is at the reachable point `to`.
static func elbow_of(
	shoulder: Vector3, to: Vector3, upper: float, lower: float, elbow := ELBOW
) -> Vector3:
	var d := shoulder.distance_to(to)
	var dir := (to - shoulder) / d
	var along := (upper * upper + d * d - lower * lower) / (2.0 * d)
	var side := (elbow - dir * elbow.dot(dir)).normalized()
	return shoulder + dir * along + side * sqrt(maxf(0.0, upper * upper - along * along))


func _at(skel: Skeleton3D, i: int) -> Vector3:
	return skel.get_bone_global_pose(_bones[i]).origin


## Moves the upper arm's bone by `way` (skeleton space).
func _move_shoulder(skel: Skeleton3D, way: Vector3) -> void:
	var parent := skel.get_bone_parent(_bones[0])
	var frame := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	var at := skel.get_bone_pose_position(_bones[0])
	skel.set_bone_pose_position(_bones[0], at + frame.inverse() * way)


## Turns bone `i` so that bone `child` lies toward `point`.
func _aim(skel: Skeleton3D, i: int, child: int, point: Vector3) -> void:
	var from := (_at(skel, child) - _at(skel, i)).normalized()
	var to := (point - _at(skel, i)).normalized()
	var now := skel.get_bone_global_pose(_bones[i]).basis.get_rotation_quaternion()
	_set_rotation(skel, i, Quaternion(from, to) * now)


## Gives bone `i` the skeleton-space rotation `want`.
func _set_rotation(skel: Skeleton3D, i: int, want: Quaternion) -> void:
	var now := skel.get_bone_global_pose(_bones[i]).basis.get_rotation_quaternion()
	var local := skel.get_bone_pose_rotation(_bones[i])
	skel.set_bone_pose_rotation(_bones[i], (local * now.inverse() * want).normalized())
