class_name ToolView
extends RefCounted
## Where a held swing tool is in the first-person view (Q-285): three key
## poses of its grip (rest, drawn back, strike) blended by ToolSwing.motion,
## and an optional fourth, "follow", that a miss swings on to.
## When the swing will strike something, the strike pose is moved so that the
## tool's working edge meets the struck point, so the tool stops on the
## surface and never goes into it. Each hand closes around the handle from the
## side its forearm comes from (hand_turn). View space: x right, y up, z back, metres.
## Numbers: the "tool_view" object of the "hands" tuning.

const POSES: Array[String] = ["rest", "draw", "strike"]
const KEYS: Array[String] = ["at", "handle", "edge"]
## Vertices this near the farthest one count as the working edge (m).
const EDGE_M := 0.003
## The grip never comes nearer to the eye than this (m).
const NEAREST_M := 0.12
## Where the right forearm comes from (the left one's is mirrored).
const ELBOW := Vector3(0.3, -0.6, 0.0)

var errors: PackedStringArray = []
## The working edge in the grip's frame (edge_of).
var edge := Vector3.ZERO

var _poses: Array[Transform3D] = []
var _contact_max_m := 0.0
var _support_m := 0.0


## Uses the "tool_view" tuning `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	_poses.clear()
	for name in POSES:
		var d: Dictionary = cfg.get(name, {})
		for key in KEYS:
			if not d.has(key):
				errors.append("tool_view: %s has no %s" % [name, key])
	if not cfg.has("contact_max_m"):
		errors.append("tool_view: missing contact_max_m")
	if not errors.is_empty():
		return false
	_contact_max_m = float(cfg.contact_max_m)
	_support_m = float(cfg.get("support_m", 0.0))
	for name in POSES:
		var d: Dictionary = cfg[name]
		_poses.append(grip_frame(_vec(d.at), _vec(d.handle), _vec(d.edge)))
	var past: Dictionary = cfg.get("follow", cfg.strike)
	_poses.append(grip_frame(_vec(past.at), _vec(past.handle), _vec(past.edge)))
	return true


## A grip at `at` with the handle's working end toward `handle` (+Y) and the
## edge toward `edge_dir` as far as it is square to the handle (+X).
static func grip_frame(at: Vector3, handle: Vector3, edge_dir: Vector3) -> Transform3D:
	var y := handle.normalized()
	var x := (edge_dir - y * edge_dir.dot(y)).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), at)


## The working edge of `item` in the frame of its grip `grip` (both relative
## to the item's parent): the mean of the vertices farthest along +X.
static func edge_of(item: Node3D, grip: Transform3D) -> Vector3:
	var far := -INF
	var sum := Vector3.ZERO
	var n := 0
	var to_grip := grip.affine_inverse()
	for m: Node in [item] + item.find_children("*", "MeshInstance3D", true, false):
		if not m is MeshInstance3D or (m as MeshInstance3D).mesh == null:
			continue
		var xf := to_grip * _relative(m as Node3D, item)
		var mesh := (m as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in vertices:
				var p := xf * v
				if p.x > far + EDGE_M:
					far = p.x
					sum = Vector3.ZERO
					n = 0
				if p.x >= far - EDGE_M:
					sum += p
					n += 1
	return sum / n if n > 0 else Vector3.ZERO


## The grip in the view for the swing `motion` (x drawn back, y in the strike,
## from 1 to 2 on toward the follow pose);
## `contact`: the point to strike in the view, or INF when there is none.
func grip(motion: Vector2, contact := Vector3.INF) -> Transform3D:
	var strike := _poses[2]
	if contact.is_finite():
		# farther points are met on the same line of sight, so the arm does
		# not stretch and the edge still covers the point on the screen
		strike.origin = contact.limit_length(_contact_max_m) - strike.basis * edge
		strike.origin.z = minf(strike.origin.z, -NEAREST_M)
	if motion.y > 1.0:
		return strike.interpolate_with(_poses[3], motion.y - 1.0)
	return _poses[0].interpolate_with(_poses[1], motion.x).interpolate_with(strike, motion.y)


## Whether the other hand holds the handle too.
func has_support() -> bool:
	return _support_m > 0.0


## The other hand's grip for the grip `at`: support_m further down the handle.
func support(at: Transform3D) -> Transform3D:
	return at.translated_local(Vector3(0.0, -_support_m, 0.0))


## How far a hand turns about the handle of the grip `at` (radians) so that its
## fingers point away from the `elbow`. `hand`: the hand's bone (its +Y points
## to the fingers) in the grip's frame before the turn.
static func hand_turn(at: Transform3D, hand: Transform3D, elbow: Vector3) -> float:
	var away := at.basis.inverse() * (at.origin - elbow)
	var fingers := hand.basis.y
	var from := Vector2(fingers.x, -fingers.z)
	var to := Vector2(away.x, -away.z)
	return from.angle_to(to) if from.length() > 1e-4 and to.length() > 1e-4 else 0.0


static func _relative(node: Node3D, root: Node3D) -> Transform3D:
	var t := root.transform
	var chain := Transform3D.IDENTITY
	var n := node
	while n != root:
		chain = n.transform * chain
		n = n.get_parent() as Node3D
	return t * chain


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
