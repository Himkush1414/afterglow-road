class_name ToolView
extends RefCounted
## Where a held swing tool is in the first-person view (Q-285): three key poses
## of its grip (rest, drawn back, strike) blended by ToolSwing.motion, and an
## optional fourth, "follow", that a miss swings on to. "classes" gives a tool
## class (or one tool, by its id) poses, an arc and a support of its own; what
## it leaves out is as for the others. Its optional "back" has the poses of every second stroke of a
## blade that cuts both ways. The grip strikes along an "arc" bulging that far
## (m). When the swing will strike something, the strike pose is moved so that
## the tool's working edge meets the struck point, so the tool stops on the
## surface and never goes into it. Each hand closes around the handle from the
## side its forearm comes from (hand_turn). View space: x right, y up, z back,
## metres. Things that do not swing can have a place too: their rest pose under
## their item id, tool class or held pose. A class that is "left" (a bow) is
## held in the left hand; the right one draws its string. Numbers: the
## "tool_view" object of the "hands" tuning.

const KEYS: Array[String] = ["at", "handle", "edge"]
## Vertices this near the farthest one count as the working edge (m).
const EDGE_M := 0.003
## The grip never comes nearer to the eye than this (m).
const NEAREST_M := 0.12
const BACK := ":back"
## Where the right forearm comes from (the left one's is mirrored).
const ELBOW := Vector3(0.3, -0.6, 0.0)

var errors: PackedStringArray = []
## The working edge in the grip's frame (edge_of).
var edge := Vector3.ZERO
## How far the other hand pulls a string back from the handle, m (0: none).
var pulled := 0.0

var _contact_max_m := 0.0
## Tool class -> {poses, arc, support_m}; "" for classes without their own.
var _sets := {}
var _set := {}


## Uses the "tool_view" tuning `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	_sets.clear()
	_set = {}
	if not cfg.has("contact_max_m"):
		errors.append("tool_view: missing contact_max_m")
	_add_set("", cfg)
	var classes: Dictionary = cfg.get("classes", {})
	for name: String in classes:
		var own := cfg.merged(classes[name], true)
		_add_set(name, own)
		if own.has("back"):
			_add_set(name + BACK, own.merged(own.back, true))
	if not errors.is_empty():
		_sets.clear()
		return false
	_contact_max_m = float(cfg.contact_max_m)
	choose(&"")
	return true


## Shows the swings of `tool_class` from now on; `back`: the stroke the other
## way, for a class that has one.
func choose(tool_class: StringName, back := false) -> void:
	var name := String(tool_class)
	_set = _sets.get(name + BACK if back else name, _sets.get(name, _sets.get("", {})))


func _add_set(name: String, cfg: Dictionary) -> void:
	var poses: Array[Transform3D] = []
	var past: Dictionary = cfg.get("follow", cfg.get("strike", {}))
	for d: Dictionary in [cfg.get("rest", {}), cfg.get("draw", {}), cfg.get("strike", {}), past]:
		if not d.has_all(KEYS):
			errors.append("tool_view: %s a pose without at, handle or edge" % name)
			return
		poses.append(grip_frame(_vec(d.at), _vec(d.handle), _vec(d.edge)))
	_sets[name] = {
		"poses": poses,
		"arc": _vec(cfg.get("arc", [0, 0, 0])),
		"support_m": float(cfg.get("support_m", 0.0)),
		"shaft_m": float(cfg.get("shaft_m", 0.0)),
		"left": bool(cfg.get("left", false)),
	}


## A grip at `at` with the handle's working end toward `handle` (+Y) and the
## edge toward `edge_dir` as far as it is square to the handle (+X).
static func grip_frame(at: Vector3, handle: Vector3, edge_dir: Vector3) -> Transform3D:
	var y := handle.normalized()
	var x := (edge_dir - y * edge_dir.dot(y)).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), at)


## The working edge of `item` in the frame of its grip `grip` (both relative
## to the item's parent): the mean of the vertices farthest along +X, or
## along the handle (+Y) for a `pointed` tool.
static func edge_of(item: Node3D, grip: Transform3D, pointed := false) -> Vector3:
	var ahead := Vector3.UP if pointed else Vector3.RIGHT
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
				if p.dot(ahead) > far + EDGE_M:
					far = p.dot(ahead)
					sum = Vector3.ZERO
					n = 0
				if p.dot(ahead) >= far - EDGE_M:
					sum += p
					n += 1
	return sum / n if n > 0 else Vector3.ZERO


## The grip in the view for the swing `motion` (x drawn back, y in the strike,
## from 1 to 2 on toward the follow pose);
## `contact`: the point to strike in the view, or INF when there is none;
## `reached`: how far the strike went, once the hand comes back from there
## (ToolSwing.reached): it takes the short way, not the way it came.
func grip(motion: Vector2, contact := Vector3.INF, reached := 0.0) -> Transform3D:
	if reached > 0.0 and motion.y < reached:
		var home := (_set.poses as Array[Transform3D])[0]
		return grip(Vector2(0.0, reached), contact).interpolate_with(home, 1.0 - motion.y / reached)
	var poses: Array[Transform3D] = _set.poses
	var strike := poses[2]
	if contact.is_finite():
		# farther points are met on the same line of sight, so the arm does
		# not stretch and the edge still covers the point on the screen
		strike.origin = contact.limit_length(_contact_max_m) - strike.basis * edge
		strike.origin.z = minf(strike.origin.z, -NEAREST_M)
	if motion.y > 1.0:
		return strike.interpolate_with(poses[3], motion.y - 1.0)
	var at := poses[0].interpolate_with(poses[1], motion.x).interpolate_with(strike, motion.y)
	at.origin += (_set.arc as Vector3) * 4.0 * motion.y * (1.0 - motion.y)
	return at


## Whether `name` has poses of its own.
func has_own(name: StringName) -> bool:
	return name != &"" and _sets.has(String(name))


## Whether tools of `tool_class` are held in the left hand.
func is_left(tool_class: StringName) -> bool:
	return bool((_sets.get(String(tool_class), {}) as Dictionary).get("left", false))


## Whether the other hand holds the handle too, or a string `pulled` back.
func has_support() -> bool:
	return (
		pulled > 0.0
		or float(_set.get("support_m", 0.0)) != 0.0
		or float(_set.get("shaft_m", 0.0)) > 0.0
	)


## The other hand's grip for the grip `at`: support_m further down the handle
## (up it when negative: a thing carried across in both hands),
## or, for a tool held by a cross bar, shaft_m along the shaft (its +X), or
## at the string.
func support(at: Transform3D) -> Transform3D:
	if pulled > 0.0:
		return at.translated_local(Vector3(-pulled, 0.0, 0.0))
	var shaft := float(_set.shaft_m)
	if shaft > 0.0:
		var b := at.basis
		return Transform3D(Basis(-b.y, b.x, b.z), at * Vector3(shaft, 0.0, 0.0))
	return at.translated_local(Vector3(0.0, -float(_set.support_m), 0.0))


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
