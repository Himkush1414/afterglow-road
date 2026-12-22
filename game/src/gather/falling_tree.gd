class_name FallingTree
extends AnimatableBody3D
## A felled tree on its way down (06 §A5.3, §A11): its near-tier mesh with a
## trunk capsule. It waits fall_delay_s, then tips about the cut toward the
## fall direction like a rod of its length, started so that it falls flat in
## its fall time (between fall_min_s and fall_max_s, picked per tree). It is
## moved, not simulated, so it cannot roll or slide: before it tips, the
## ground along the fall line gives the line the trunk will rest on. There it
## knocks once, `landed` is emitted, and it stays as it is.
## Trunks lean and bend, so the mesh is looked at: going down, the look turns
## until its trunk follows the capsule, and the trunk rests on its underside.
## Numbers: the "felling" tuning.

## The trunk touched the ground (or anything) away from the cut at `at`.
signal hit_ground(tree_id: int, at: Vector3)
## The tree came to rest with its trunk base at `xform` (frozen from now on).
signal landed(tree_id: int, xform: Transform3D)

const KEYS: Array[String] = [
	"fall_delay_s",
	"fall_min_s",
	"fall_max_s",
	"stump_h_m",
]
## Physics layer 5 (trees); lies on terrain, static world, structures and
## props (05 §6).
const LAYER := 5
const LIES_ON := 0b1111
## The ground is looked at this often along the trunk, metres.
const PROBE_STEP_M := 1.0
## The trunk's balance point, as a share of its length.
const BALANCE := 0.45
## Over a bump or an edge the cut end may rise this much; if it would rise
## more, the tree leans on what it hit instead.
const LIFT_MAX_M := 1.0
## The trunk beds this share of its radius into what it lies on.
const BED := 0.2
## The top springs up this far once after the hit, over KNOCK_S.
const KNOCK_M := 0.3
const KNOCK_S := 0.5
## ground_under() looks this far above and below, metres.
const UNDER_M := 3.0
## Vertex colours below this are the trunk (g: leaf, b: branch order).
const TRUNK := 0.01

var tree_id := -1
## Tree length from the cut to the top (m).
var length_m := 0.0
## Length of its trunk (m); above it there are only branches.
var trunk_m := 0.0
## The fall time this tree was set up with (s).
var fall_s := 0.0
## Seconds since tipping began (-1 while waiting).
var tipping_s := -1.0
## Seconds from tipping to the first contact away from the cut (-1: none).
var hit_s := -1.0
var is_landed := false
## The crown came off (strip()).
var bare := false

var _axis := Vector3.ZERO
var _dir := Vector3.ZERO
var _radius := 0.0
var _spin := 0.0
var _wait := 0.0
## The angle from upright now, and where the trunk comes to rest.
var _angle := 0.0
var _rest_angle := PI / 2.0
var _cut := Vector3.ZERO
var _rest_at := Vector3.ZERO
## The look's own tree material and how far its trunk leans in the wind.
var _look: ShaderMaterial = null
var _flex := 0.0
## The look standing, and the turn that lays its trunk along the axis.
var _mesh_node: MeshInstance3D = null
var _upright := Transform3D.IDENTITY
var _lean := Quaternion.IDENTITY
## How far the trunk reaches toward the ground at each step of its length.
var _reach := PackedFloat32Array()


## The keys of the "felling" tuning `cfg` this body needs that are missing.
static func missing(cfg: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in KEYS:
		if not cfg.has(key):
			out.append("felling: missing %s" % key)
	return out


## The initial spin (rad/s) that makes a uniform rod of `length_m`, hinged
## at its foot, fall from upright to flat in `seconds`.
static func spin_for(seconds: float, length_m: float) -> float:
	var lo := 1e-6
	var hi := 20.0
	for _i in 48:
		var mid := sqrt(lo * hi)
		if _rod_fall_s(mid, length_m) > seconds:
			lo = mid
		else:
			hi = mid
	return sqrt(lo * hi)


## Time for the rod of `length_m` starting at spin `w0` to turn 90°.
static func _rod_fall_s(w0: float, length_m: float) -> float:
	var k := _pull(length_m)
	var theta := 0.0
	var w := w0
	var t := 0.0
	var dt := 0.002
	while theta < PI / 2.0 and t < 60.0:
		w += k * sin(theta) * dt
		theta += w * dt
		t += dt
	return t


## How fast gravity speeds up the spin of a rod of `length_m` hinged at its
## foot, per sine of its angle from upright (rad/s²).
static func _pull(length_m: float) -> float:
	return 3.0 * 9.81 / (2.0 * maxf(length_m, 0.1))


## A copy of the tree material `m` with the tier fade off (a single falling
## tree is shown at any distance); null stays null, other materials are
## returned as they are.
static func unfaded(m: Material) -> Material:
	if m is ShaderMaterial:
		var own := (m as ShaderMaterial).duplicate() as ShaderMaterial
		own.set_shader_parameter("tier_fade", false)
		return own
	return m


## Sets up tree `id` of `def` standing on the ground point `base` (engine)
## with its record `yaw` and `scale`, drawn with `mesh` (null: a plain
## trunk), to fall toward `fall_yaw` (angle of the map (x, z) direction);
## `cfg` is the "felling" tuning. Add to the tree after setup.
func setup(
	id: int,
	def: TreeDef,
	base: Vector3,
	yaw: float,
	scale: float,
	fall_yaw: float,
	mesh: Mesh,
	cfg: Dictionary
) -> void:
	tree_id = id
	var stump := float(cfg.stump_h_m)
	var length := maxf(def.height_m * scale - stump, 1.0)
	length_m = length
	var radius := maxf(def.trunk_r_m * scale, 0.05)
	name = "FallingTree%d" % id
	position = base + Vector3.UP * stump
	collision_layer = 1 << (LAYER - 1)
	collision_mask = 0
	sync_to_physics = false
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	shape.shape = capsule
	add_child(shape)
	var look := MeshInstance3D.new()
	look.name = "Look"
	if mesh != null:
		look.mesh = mesh
		look.material_override = unfaded(mesh.surface_get_material(0))
		_look = look.material_override as ShaderMaterial
		if _look != null and _look.get_shader_parameter("flex") != null:
			_flex = float(_look.get_shader_parameter("flex"))
		look.transform = Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), Vector3.DOWN * stump
		)
	else:
		var trunk := CylinderMesh.new()
		trunk.top_radius = radius * 0.6
		trunk.bottom_radius = radius
		trunk.height = length
		look.mesh = trunk
		look.position = Vector3.UP * length / 2.0
	add_child(look)
	_mesh_node = look
	_upright = look.transform
	var u := float(((id * 2654435761) >> 8) & 0xFFFF) / 65535.0
	fall_s = lerpf(float(cfg.fall_min_s), float(cfg.fall_max_s), u)
	_dir = Vector3(cos(fall_yaw), 0.0, sin(fall_yaw))
	_axis = Vector3.UP.cross(_dir).normalized()
	_radius = radius
	_measure(trunk_points(mesh, _upright) if mesh != null else PackedVector3Array())
	capsule.height = maxf(trunk_m, 2.0 * radius)
	shape.position = Vector3.UP * capsule.height / 2.0
	_cut = position
	_rest_at = position
	_spin = spin_for(fall_s, length)
	_wait = float(cfg.fall_delay_s)


## The vertices of the trunk of tree mesh `mesh` above the cut, placed by
## `at` (empty: the mesh does not tell its trunk from its branches).
static func trunk_points(mesh: Mesh, at: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var arrays := mesh.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_COLOR] == null:
		return out
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in points.size():
		if colours[i].b < TRUNK and colours[i].g < TRUNK:
			var p := at * points[i]
			if p.y >= 0.0:
				out.append(p)
	return out


## Works out the trunk's length, its lean and its reach toward the ground
## from its `points` (none: a straight trunk as long as the tree).
func _measure(points: PackedVector3Array) -> void:
	trunk_m = length_m
	_reach.clear()
	_reach.resize(maxi(ceili(length_m / PROBE_STEP_M), 4) + 1)
	_reach.fill(_radius)
	if points.is_empty():
		return
	var top := Vector3.ZERO
	for p in points:
		top = p if p.y > top.y else top
	if top.y < 2.0 * _radius:
		return
	_lean = Quaternion(top.normalized(), Vector3.UP)
	trunk_m = minf(top.length(), length_m)
	var n := _reach.size() - 1
	_reach.fill(-INF)
	for p in points:
		var q := _lean * p
		var k := clampi(roundi(q.y / length_m * n), 0, n)
		_reach[k] = maxf(_reach[k], q.dot(_dir))
	var last := roundi(trunk_m / length_m * n)
	for k in range(0, last + 1):  # steps between two rings of the mesh
		if _reach[k] == -INF:
			_reach[k] = _reach[k - 1] if k > 0 else _radius


func _physics_process(delta: float) -> void:
	if is_landed:
		return
	if tipping_s < 0.0:
		_wait -= delta
		if _wait <= 0.0:
			_find_rest()
			tipping_s = 0.0
		return
	tipping_s += delta
	if hit_s >= 0.0:
		_knock()
		return
	_spin += _pull(length_m) * sin(_angle) * delta
	_angle += _spin * delta
	if _angle >= _rest_angle:
		hit_s = tipping_s
		_pose(_rest_angle)
		hit_ground.emit(tree_id, global_transform * (Vector3.UP * length_m))
	else:
		_pose(_angle)


## Lays the tree down where it would come to rest and announces it landed
## (no-op once landed); used when too many trees fall at once.
func settle() -> void:
	if is_landed:
		return
	if tipping_s < 0.0:
		_find_rest()
	_rest()


## Takes the leaves and branches off the look; the trunk stays.
func strip() -> void:
	bare = true
	if _look != null:
		_look.set_shader_parameter("bare", true)


## The point on what lies under `at` (near the trunk), or `at` itself.
func ground_under(at: Vector3) -> Vector3:
	var top := at + Vector3.UP * UNDER_M
	var y := _ray_down(get_world_3d().direct_space_state, top, 2.0 * UNDER_M)
	return Vector3(at.x, y, at.z) if y != -INF else at


## The spring after the hit: up and back once, then at rest.
func _knock() -> void:
	var u := (tipping_s - hit_s) / KNOCK_S
	if u >= 1.0:
		_rest()
	else:
		_pose(_rest_angle - KNOCK_M / length_m * sin(PI * u) * (1.0 - u))


func _rest() -> void:
	is_landed = true
	_pose(_rest_angle)
	landed.emit(tree_id, global_transform)


## Turns the tree to `angle` from upright; near the end of the fall its cut
## end comes off the stump to where it rests. Its trunk leans in the wind
## less and less, not at all once it lies.
func _pose(angle: float) -> void:
	var down := smoothstep(0.5, 1.0, angle / _rest_angle)
	var at := _cut.lerp(_rest_at, down)
	global_transform = Transform3D(Basis(_axis, angle), at)
	var turn := Basis(Quaternion.IDENTITY.slerp(_lean, down))
	_mesh_node.transform = Transform3D(turn, Vector3.ZERO) * _upright
	if _look != null:
		_look.set_shader_parameter("flex", _flex * (1.0 - down))


## Finds where the trunk will lie from the heights under the fall line.
func _find_rest() -> void:
	var space := get_world_3d().direct_space_state
	var foot := _ray_down(space, _cut + Vector3.UP * 0.1, 2.0 * length_m)
	var bed := _radius * BED
	var ground := PackedVector2Array(
		[Vector2(0.0, (foot if foot != -INF else _cut.y) + _reach[0] - bed)]
	)
	var n := _reach.size() - 1
	for i in range(1, n + 1):
		if _reach[i] == -INF:
			break  # only branches from here on
		var d := length_m * i / n
		var y := _ray_down(space, _cut + _dir * d + Vector3.UP * length_m, 2.0 * length_m)
		if y != -INF:
			ground.append(Vector2(d, y + _reach[i] - bed))
	var line := rest_line(ground, trunk_m * BALANCE)
	_rest_angle = PI / 2.0 - atan(line.y)
	_rest_at = Vector3(_cut.x, line.x, _cut.z)


func _ray_down(space: PhysicsDirectSpaceState3D, from: Vector3, reach: float) -> float:
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * reach, LIES_ON)
	var hit := space.intersect_ray(ray)
	return (hit.position as Vector3).y if not hit.is_empty() else -INF


## The line [height at the cut end, slope] a rigid trunk rests on over
## `ground` (points (distance from the cut end, height of the axis when the
## trunk touches the ground there), the first at the
## cut end) when it balances at distance `balance`: the two points on either
## side of the balance point that carry it highest there. When that would
## lift the cut end too far, the end stays down and the trunk leans on the
## highest point in its way.
static func rest_line(ground: PackedVector2Array, balance: float) -> Vector2:
	var foot := ground[0].y
	var best := Vector2(foot, 0.0)
	var top := -INF
	for a in ground:
		for b in ground:
			if a.x > balance or b.x <= balance:
				continue
			var slope := (b.y - a.y) / (b.x - a.x)
			var at := a.y + slope * (balance - a.x)
			if at > top:
				top = at
				best = Vector2(a.y - slope * a.x, slope)
	if best.x - foot <= LIFT_MAX_M:
		return best
	var lean := -INF
	for p in ground.slice(1):
		lean = maxf(lean, (p.y - foot) / p.x)
	return Vector2(foot, lean)
