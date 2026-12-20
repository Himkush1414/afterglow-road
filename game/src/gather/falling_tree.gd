class_name FallingTree
extends RigidBody3D
## A felled tree on its way down (06 §A5.3, §A6, §A11): its near-tier mesh
## with a trunk capsule, hinged at the cut (stump height). It waits
## fall_delay_s, then tips toward the fall direction with the spin that
## makes a rod of its length fall flat in its fall time (between fall_min_s
## and fall_max_s, picked per tree). When the trunk first touches something
## away from the cut, the hinge lets go so it can roll and slide; once at
## rest, or rest_max_s after tipping, it is frozen and `landed` is emitted.
## Numbers: the "felling" tuning.

## The trunk touched the ground (or anything) away from the cut at `at`.
signal hit_ground(tree_id: int, at: Vector3)
## The tree came to rest with its trunk base at `xform` (frozen from now on).
signal landed(tree_id: int, xform: Transform3D)

const KEYS: Array[String] = [
	"fall_delay_s",
	"fall_min_s",
	"fall_max_s",
	"rest_max_s",
	"stump_h_m",
	"mass_young_kg",
	"mass_mature_kg",
	"mass_old_kg",
]
## Physics layer 5 (trees); collides with terrain, static world, structures
## and props (05 §6).
const LAYER := 5
const MASK := 0b1111
## A contact nearer than this to the cut is the stump, not the ground.
const PIVOT_CLEAR_M := 1.0
## Below these speeds for REST_S the tree is at rest.
const REST_SPEED := 0.15
const REST_S := 0.5

var tree_id := -1
## Trunk length from the cut to the top (m).
var length_m := 0.0
## The fall time this tree was set up with (s).
var fall_s := 0.0
## Seconds since tipping began (-1 while waiting).
var tipping_s := -1.0
## Seconds from tipping to the first contact away from the cut (-1: none).
var hit_s := -1.0
var is_landed := false

var _cfg := {}
var _axis := Vector3.ZERO
var _spin := 0.0
var _wait := 0.0
var _calm := 0.0
var _hinge: HingeJoint3D = null
var _hit_at := Vector3.ZERO
var _hit := false
var _kick := false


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
	var k := 3.0 * 9.81 / (2.0 * maxf(length_m, 0.1))
	var theta := 0.0
	var w := w0
	var t := 0.0
	var dt := 0.002
	while theta < PI / 2.0 and t < 60.0:
		w += k * sin(theta) * dt
		theta += w * dt
		t += dt
	return t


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
	_cfg = cfg
	var stump := float(cfg.stump_h_m)
	var length := maxf(def.height_m * scale - stump, 1.0)
	length_m = length
	var radius := maxf(def.trunk_r_m * scale, 0.05)
	name = "FallingTree%d" % id
	position = base + Vector3.UP * stump
	collision_layer = 1 << (LAYER - 1)
	collision_mask = MASK
	mass = float(cfg.get("mass_%s_kg" % def.size, cfg.mass_mature_kg))
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	contact_monitor = true
	max_contacts_reported = 8
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(length, 2.0 * radius)
	shape.shape = capsule
	shape.position = Vector3.UP * capsule.height / 2.0
	add_child(shape)
	var look := MeshInstance3D.new()
	look.name = "Look"
	if mesh != null:
		look.mesh = mesh
		look.material_override = unfaded(mesh.surface_get_material(0))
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
	var u := float(((id * 2654435761) >> 8) & 0xFFFF) / 65535.0
	fall_s = lerpf(float(cfg.fall_min_s), float(cfg.fall_max_s), u)
	var dir := Vector3(cos(fall_yaw), 0.0, sin(fall_yaw))
	_axis = Vector3.UP.cross(dir).normalized()
	_spin = spin_for(fall_s, length)
	_wait = float(cfg.fall_delay_s)


func _ready() -> void:
	_hinge = HingeJoint3D.new()
	_hinge.name = "Hinge"
	add_sibling.call_deferred(_hinge)
	_hinge.ready.connect(_attach_hinge, CONNECT_ONE_SHOT)


func _attach_hinge() -> void:
	# The hinge's local Z is its axis; with only node_a set it holds the
	# body to the world at the cut.
	_hinge.global_transform = Transform3D(Basis.looking_at(-_axis, Vector3.UP), global_position)
	_hinge.node_a = _hinge.get_path_to(self)


func _exit_tree() -> void:
	_release()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _kick:
		_kick = false
		# A turn about the cut, not the centre of mass: the hinge would
		# otherwise take away three quarters of a rod's spin.
		state.angular_velocity = _axis * _spin
		state.linear_velocity = state.angular_velocity.cross(state.center_of_mass)
	if _hit or tipping_s < 0.0:
		return
	for i in state.get_contact_count():
		var at := state.get_contact_collider_position(i)
		if at.distance_to(global_position) > PIVOT_CLEAR_M:
			_hit = true
			_hit_at = at
			return


func _physics_process(delta: float) -> void:
	if is_landed:
		return
	if tipping_s < 0.0:
		_wait -= delta
		if _wait <= 0.0 and _hinge != null and _hinge.is_inside_tree():
			tipping_s = 0.0
			freeze = false
			_kick = true
		return
	tipping_s += delta
	if _hit and hit_s < 0.0:
		hit_s = tipping_s
		_release()
		hit_ground.emit(tree_id, _hit_at)
	var calm := linear_velocity.length() < REST_SPEED and angular_velocity.length() < REST_SPEED
	_calm = _calm + delta if calm and hit_s >= 0.0 else 0.0
	if _calm >= REST_S or sleeping or tipping_s >= float(_cfg.rest_max_s):
		_rest()


## Freezes the tree where it is now and announces it landed (no-op once
## landed); used when too many fallen trees are awake.
func settle() -> void:
	if not is_landed:
		_rest()


func _rest() -> void:
	_release()
	is_landed = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	landed.emit(tree_id, global_transform)


func _release() -> void:
	if _hinge != null and is_instance_valid(_hinge):
		_hinge.queue_free()
	_hinge = null
