class_name PlayerMotor
extends CharacterBody3D
## The player's physics body (10 §4): a capsule that never rotates, moved
## by `move_and_slide` from intents its owner sets before each physics tick
## (it never reads Input). Ground movement with gaits and direction factors,
## acceleration, slopes (walkable, climbed on hands and feet, sliding, wall), step-up by `test_move`
## (10 §4.2), crouching, jumping with coyote time and an input buffer, the
## fall-damage hook and mantling. Numbers come from the "movement" tuning
## group.
##
## A capsule meets a stair edge with its rounded bottom, so the step-up
## measures the tread with a ray beyond the capsule's front, lifts the body
## by the rise and carries it level until its axis is over the tread; going
## down, a walkable surface within the step height under the axis counts
## as ground (Q-120).

## Raised when a step-up moved the body up by `rise_m`.
signal stepped(rise_m: float)
## Raised when the body leaves the ground by a jump.
signal jumped
## Raised on touching the floor after being airborne: the downward speed and
## the fall damage it causes (10 §4.1; Vitals applies it).
signal landed(impact_ms: float, damage_hp: float)
## Raised when a mantle starts, with the height climbed.
signal mantle_started(rise_m: float)
## Raised when the body starts / stops swimming (10 §4.2: tools are stowed,
## carried objects dropped, a lit torch goes out).
signal swim_started
signal swim_ended

enum State { GROUNDED, AIRBORNE, MANTLING, SWIMMING }
enum Carry { NONE, SHOULDER, FRONT }

## Shortest horizontal probe of the step-up test, metres (10 §4.2).
## Physics layers (05 §6): the player body is on layer 6 and is stopped by
## terrain (1), static world such as cliffs and buildings (2), player
## structures (3), tree trunks and stumps (5) and animals (7). Props and
## items (4) do not block it.
const LAYER := 6
const MASK := (1 << 0) | (1 << 1) | (1 << 2) | (1 << 4) | (1 << 6)
const STEP_PROBE_MIN_M := 0.05
## A step must rise at least this much above the feet, metres.
const STEP_RISE_MIN_M := 0.02
## The step-up test looks this much below the step height, metres.
const STEP_DOWN_EXTRA_M := 0.05
## Pushes a sliding body into its slope so the contact holds, m/s.
const SLIDE_PRESS_MS := 0.5
## A slope is climbed when the intents point up it at least this much (cosine).
const CLIMB_CONE := 0.5
## A step lifts the body this much over the measured rise, metres.
const STEP_LIFT_M := 0.005
const KEYS: Array[String] = [
	"capsule_radius_m",
	"stand_height_m",
	"crouch_height_m",
	"walk_ms",
	"jog_ms",
	"sprint_ms",
	"crouch_ms",
	"back_mult",
	"strafe_mult",
	"accel_ms2",
	"decel_ms2",
	"air_accel_ms2",
	"gravity_ms2",
	"step_m",
	"walk_slope_deg",
	"wall_slope_deg",
	"slide_ms2",
	"climb_max_deg",
	"climb_ms",
	"climb_steep_ms",
	"climb_accel_ms2",
	"sprint_cone_deg",
	"step_return_ms",
	"jump_ms",
	"coyote_s",
	"jump_buffer_s",
	"fall_safe_ms",
	"fall_hp_per_ms",
	"mantle_min_m",
	"mantle_max_m",
	"mantle_depth_m",
	"mantle_room_m",
	"mantle_reach_m",
	"mantle_s",
	"wade_depth_m",
	"wade_mult",
	"swim_depth_m",
	"swim_exit_depth_m",
	"swim_ms",
	"swim_feet_below_m",
	"swim_rise_ms",
	"load_slope",
	"load_no_jump_ratio",
	"load_max_ratio",
]
## A jump uphill gets the speed the slope rises at under the feet, up to this
## (m/s), so that it leaves the ground as high as on the level.
const JUMP_RISE_MAX_MS := 4.0
## Pushing off a slope that is climbed or slid down gives this share of a jump.
const SLOPE_JUMP := 0.9
## How far before and behind the feet the grade is measured, metres, and how
## far above and below them the ground is looked for.
const GRADE_REACH_M := 0.9
const GRADE_DEPTH_M := 2.0
## Deeper than this under the ground the body is put back onto it, metres.
const SUNK_M := 0.4
## A contact is a face when a ray this long finds a normal this near to its own.
const FACE_RAY_M := 0.15
const FACE_DOT := 0.985
## Share of a mantle's time spent rising; the rest moves onto the top.
const MANTLE_RISE_SHARE := 0.6

var errors: PackedStringArray = []
## Intents for the next tick, set by the owner: move as from
## InputRouter.move_vector() (x right, y back; length up to 1), look yaw in
## radians (0 faces −Z), and the gait and stance wishes.
var move := Vector2.ZERO
var yaw := 0.0
var sprint := false
var walk := false
var crouch := false
## Jump held (press_jump() marks the press): holding it while airborne
## mantles onto an obstacle in reach (10 §4.2).
var jump_held := false
## Cleared by the stamina rules (exhausted) to refuse jumps and sprint.
var jump_allowed := true
var sprint_allowed := true
## Load ratio r = carried kg / capacity (12 §2), set by the inventory:
## above 1 the speed falls by load_slope per unit and sprint is refused,
## above load_no_jump_ratio jumping too (10 §4.1).
var load_ratio := 0.0
## What the player carries (10 §4.1): shoulder (log) — jog, no sprint, no
## mantle; front (furniture) — walk speed at most, no jump, no mantle.
var carry_mode := Carry.NONE
## Multiplies every speed on foot (ExploreMode).
var boost := 1.0
## True when the last tick moved at sprint speed.
var sprinting := false
## Water query: an object with depth_at(pos) and surface_y(pos) (Water), or
## null for dry land.
var water: Object = null
## Water depth above the ground at the body, metres (0 on dry land).
var depth_m := 0.0
var state := State.GROUNDED
## State, read by camera, body and tests.
var crouched := false
var sliding := false
## Going up a slope too steep to walk, on hands and feet, because the intents
## push into it; and how steep it is, 0 (just too steep to walk) to 1.
var climbing := false
var climb_steep := 0.0
## Slope of the ground along the view's heading, radians (up is positive);
## kept while in the air.
var grade := 0.0
## Height of the land at engine x, z, or unset: the body never stays under it.
var land_at := Callable()
## The hollow places under the land, where that does not hold, and land nobody
## can climb; or null.
var caves: Caves
## Height the recent steps added that the view has not caught up with yet:
## camera and rig subtract it; it returns to 0 at step_return_ms (10 §4.2).
var step_offset_m := 0.0
## step_offset_m at the start of the last tick: the view interpolates
## between the two like the body's transform.
var step_offset_prev_m := 0.0

var _cfg := {}
var _shape := CapsuleShape3D.new()
var _collider := CollisionShape3D.new()
var _slope_normal := Vector3.ZERO
## Horizontal distance still to carry the body level after a step-up.
var _carry_m := 0.0
var _carry_dir := Vector3.ZERO
var _jump_buffer_s := 0.0
## True from a jump until the body stops rising: ground below does not count.
var _rising := false
## Highest feet height since the body last stood on the floor or slid down a
## slope: the impact speed of a landing is the free-fall speed from there.
var _air_top_y := 0.0
var _coyote_s := 0.0
## The mantle under way: [elapsed s, start, raised, landing].
var _mantle: Array = []


func _init() -> void:
	collision_layer = 1 << (LAYER - 1)
	collision_mask = MASK
	_collider.shape = _shape
	add_child(_collider)


## Takes the "movement" tuning group; false with `errors` when a key is
## missing.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("movement: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	motion_mode = MOTION_MODE_GROUNDED
	up_direction = Vector3.UP
	floor_max_angle = deg_to_rad(float(cfg.walk_slope_deg))
	floor_snap_length = float(cfg.step_m)
	floor_constant_speed = true
	floor_stop_on_slope = true
	_shape.radius = float(cfg.capsule_radius_m)
	crouched = false
	_set_height(float(cfg.stand_height_m))
	return true


## Asks for a jump: done within jump_buffer_s once the body may jump; a
## mantle in reach is taken instead.
func press_jump() -> void:
	_jump_buffer_s = float(_cfg.get("jump_buffer_s", 0.0))


## Puts the body at engine position `at`, at rest and as if it had not fallen.
func put(at: Vector3) -> void:
	global_position = at
	velocity = Vector3.ZERO
	_air_top_y = at.y
	_carry_m = 0.0
	_mantle = []
	if state == State.MANTLING:
		state = State.GROUNDED
	step_offset_m = 0.0
	step_offset_prev_m = 0.0
	reset_physics_interpolation()


## Grounded in the sense of the movement states (10 §4.3): on the floor,
## being carried onto a step, or with a walkable surface within the step
## height under the body's axis.
func is_grounded() -> bool:
	return is_on_floor() or _carry_m > 0.0 or _ground_below() >= 0.0


## Capsule height now in use, metres.
func height_m() -> float:
	return _shape.height


func _physics_process(delta: float) -> void:
	if not _cfg.is_empty():
		tick(delta)


## Metres of water over the feet: on a bridge or a pier none, however deep the
## water under it is. A swimmer counts the water down to the bed.
func _water_over_feet() -> float:
	if water == null:
		return 0.0
	var deep := float(water.depth_at(global_position))
	if deep <= 0.0 or state == State.SWIMMING:
		return deep
	return clampf(float(water.surface_y(global_position)) - global_position.y, 0.0, deep)


## One physics tick of `delta` seconds.
func tick(delta: float) -> void:
	step_offset_prev_m = step_offset_m
	climbing = false
	if state == State.MANTLING:
		_mantle_tick(delta)
		return
	depth_m = _water_over_feet()
	if state == State.SWIMMING and depth_m < float(_cfg.swim_exit_depth_m):
		state = State.GROUNDED
		swim_ended.emit()
	elif state != State.SWIMMING and depth_m > float(_cfg.swim_depth_m):
		state = State.SWIMMING
		_carry_m = 0.0
		_rising = false
		if crouched and can_stand():
			crouched = false
			_set_height(float(_cfg.stand_height_m))
		swim_started.emit()
	if state == State.SWIMMING:
		_swim_tick(delta)
		return
	_update_stance()
	_jump_buffer_s = maxf(0.0, _jump_buffer_s - delta)
	var grounded := is_grounded()
	_coyote_s = float(_cfg.coyote_s) if grounded else maxf(0.0, _coyote_s - delta)
	var grip := caves == null or not caves.is_steep(global_position)
	var may_mantle := carry_mode == Carry.NONE and grip
	if may_mantle and (_jump_buffer_s > 0.0 or (jump_held and not grounded)) and _start_mantle():
		return
	var jump := (
		_jump_buffer_s > 0.0
		and (grounded or _coyote_s > 0.0 or (_slope_normal != Vector3.ZERO and grip))
		and not crouched
		and can_jump()
	)
	var jump_ms := _jump_speed(grounded) if jump else 0.0
	if jump:
		_jump_buffer_s = 0.0
		_coyote_s = 0.0
		_carry_m = 0.0
		_rising = true
	var target := target_velocity()
	var h := Vector3(velocity.x, 0.0, velocity.z)
	var on_floor := is_on_floor()
	var rate := float(_cfg.air_accel_ms2)
	if grounded and not jump:
		rate = float(_cfg.accel_ms2 if target != Vector3.ZERO else _cfg.decel_ms2)
	h = h.move_toward(target, rate * delta)
	var on_slope := not jump and _carry_m <= 0.0 and _slope_normal != Vector3.ZERO
	climbing = on_slope and _pushes_up(_slope_normal)
	sliding = on_slope and not climbing and not on_floor
	# Gravity in two half steps around the move: the parabola is exact.
	var falls := (not on_floor or jump) and not on_slope and _carry_m <= 0.0
	if climbing:
		velocity = _climb_velocity(target, delta)
	elif sliding:
		velocity = _slide_velocity(target, delta)
	else:
		velocity = Vector3(h.x, jump_ms if jump else velocity.y, h.z)
		if falls:
			velocity.y -= float(_cfg.gravity_ms2) * delta * 0.5
	if (on_floor or _carry_m > 0.0) and not jump and not climbing:
		_step(h * delta)
	_air_top_y = global_position.y if on_floor else maxf(_air_top_y, global_position.y)
	if _carry_m > 0.0:
		_carry_level(delta)
	else:
		_slide(delta)
	if falls and not is_on_floor():
		velocity.y -= float(_cfg.gravity_ms2) * delta * 0.5
	if is_on_floor() and not on_floor:
		var drop := maxf(0.0, _air_top_y - global_position.y)
		var impact := sqrt(2.0 * float(_cfg.gravity_ms2) * drop)
		var safe := float(_cfg.fall_safe_ms)
		landed.emit(impact, maxf(0.0, impact - safe) * float(_cfg.fall_hp_per_ms))
	_slope_normal = _sliding_normal()
	if _slope_normal != Vector3.ZERO:  # the slope carries the body: only the speed it has counts
		var down_ms := maxf(0.0, -velocity.y)
		_air_top_y = global_position.y + down_ms * down_ms / (2.0 * float(_cfg.gravity_ms2))
	step_offset_m = move_toward(step_offset_m, 0.0, float(_cfg.step_return_ms) * delta)
	_rising = _rising and velocity.y > 0.0 and not is_on_floor()
	state = State.GROUNDED if climbing or is_grounded() else State.AIRBORNE
	if state == State.GROUNDED:
		grade = _grade_ahead()
	_stay_on_land()
	if jump:
		jumped.emit()


## Upward speed of a jump that starts now: the jump itself and, from the
## floor, how fast the slope ahead rises at the speed the body has.
func _jump_speed(grounded: bool) -> float:
	var own := float(_cfg.jump_ms)
	if not grounded and _slope_normal != Vector3.ZERO:
		return own * SLOPE_JUMP
	var hit := _ray_down(global_position + Vector3.UP * STEP_LIFT_M * 10.0, floor_snap_length)
	if not is_on_floor() and hit.is_empty():
		return own
	var n: Vector3 = get_floor_normal() if is_on_floor() else hit.normal
	var rise := -(velocity.x * n.x + velocity.z * n.z) / maxf(n.y, 0.1)
	return own + clampf(rise, 0.0, JUMP_RISE_MAX_MS)


## Slope between the ground before and behind the feet; what is too deep or
## too high there (an edge, a wall) does not count.
func _grade_ahead() -> float:
	if climbing:
		return _slope_normal.angle_to(Vector3.UP)
	var ahead := Vector3.FORWARD.rotated(Vector3.UP, yaw) * GRADE_REACH_M
	var y: Array[float] = []
	for side: float in [1.0, -1.0]:
		var from := global_position + ahead * side + Vector3.UP * GRADE_DEPTH_M
		var hit := _ray_down(from, GRADE_DEPTH_M * 2.0)
		if hit.is_empty() or (hit.position as Vector3).y > from.y - 0.05:
			return 0.0
		y.append((hit.position as Vector3).y)
	return atan2(y[0] - y[1], GRADE_REACH_M * 2.0)


## Puts a body that came under the land back onto it.
func _stay_on_land() -> void:
	if not land_at.is_valid():
		return
	var at := global_position
	var top := float(land_at.call(at.x, at.z))
	if at.y >= top - SUNK_M:
		return
	var home := caves.home(at) if caves != null else Vector3.INF
	if home != at:
		put(home if home.is_finite() else Vector3(at.x, top + STEP_LIFT_M, at.z))


## Is the body swimming?
func is_swimming() -> bool:
	return state == State.SWIMMING


## Wading: water between the wade and the swim depth.
func is_wading() -> bool:
	return state != State.SWIMMING and depth_m >= float(_cfg.wade_depth_m)


## Swimming at the surface (10 §4.1): swim speed along the intents, no
## sprint, no gravity, feet held swim_feet_below_m under the surface (eyes
## just above it), no diving.
func _swim_tick(delta: float) -> void:
	var m := move.limit_length(1.0)
	var target := Vector3(m.x, 0.0, m.y).rotated(Vector3.UP, yaw) * float(_cfg.swim_ms)
	var h := Vector3(velocity.x, 0.0, velocity.z)
	var rate := float(_cfg.accel_ms2 if target != Vector3.ZERO else _cfg.decel_ms2)
	h = h.move_toward(target, rate * delta)
	var goal := float(water.surface_y(global_position)) - float(_cfg.swim_feet_below_m)
	var rise := float(_cfg.swim_rise_ms)
	var vy := clampf((goal - global_position.y) / delta, -rise, rise)
	velocity = Vector3(h.x, vy, h.z)
	move_and_slide()
	_air_top_y = global_position.y
	_jump_buffer_s = 0.0
	step_offset_m = move_toward(step_offset_m, 0.0, float(_cfg.step_return_ms) * delta)


## move_and_slide; a riser met during the slide is stepped from there with
## the speed it had, carrying on for the rest of the tick's motion.
func _slide(delta: float) -> void:
	var before := velocity
	var at := global_position
	move_and_slide()
	var flat := Vector3(before.x, 0.0, before.z)
	if is_grounded() and is_on_wall() and _step(flat * delta):
		velocity = flat
		var moved := Vector2(global_position.x - at.x, global_position.z - at.z).length()
		var left := flat.length() * delta - moved
		if left > 0.0:
			_carry_level(left / flat.length())


## Starts a mantle when MantleProbe finds one ahead; true when it did.
func _start_mantle() -> bool:
	var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	var found := MantleProbe.find(self, _cfg, _shape.radius, forward)
	if found.is_empty():
		return false
	_jump_buffer_s = 0.0
	_carry_m = 0.0
	if bool(found.crouch) and not crouched:
		crouched = true
		_set_height(float(_cfg.crouch_height_m))
	_mantle = [0.0, global_position, found.raised, found.landing, found.rise]
	velocity = Vector3.ZERO
	state = State.MANTLING
	mantle_started.emit(float(found.rise))
	return true


## Moves the body along the mantle path (up, then onto the top) over
## mantle_s, longer onto a high top; no input, no gravity.
func _mantle_tick(delta: float) -> void:
	var total := float(_cfg.mantle_s) * MantleProbe.effort(_mantle[4])
	_mantle[0] = float(_mantle[0]) + delta
	var u := clampf(float(_mantle[0]) / total, 0.0, 1.0)
	var a: Vector3 = _mantle[1]
	var b: Vector3 = _mantle[2]
	var c: Vector3 = _mantle[3]
	if u < MANTLE_RISE_SHARE:
		global_position = a.lerp(b, u / MANTLE_RISE_SHARE)
	else:
		global_position = b.lerp(c, (u - MANTLE_RISE_SHARE) / (1.0 - MANTLE_RISE_SHARE))
	velocity = Vector3.ZERO
	if u >= 1.0:
		_mantle = []
		_air_top_y = global_position.y
		state = State.GROUNDED
		apply_floor_snap()


## Horizontal velocity the intents ask for (world space): gait speed, the
## backward and strafe factors, turned by yaw.
func target_velocity() -> Vector3:
	sprinting = false
	var m := move.limit_length(1.0)
	if m == Vector2.ZERO:
		return Vector3.ZERO
	var speed := float(_cfg.jog_ms)
	if crouched:
		speed = float(_cfg.crouch_ms)
	elif sprint and _sprint_allowed(m) and can_sprint():
		speed = float(_cfg.sprint_ms)
		sprinting = true
	elif walk:
		speed = float(_cfg.walk_ms)
	if carry_mode == Carry.FRONT:
		speed = minf(speed, float(_cfg.walk_ms))
	if is_wading():
		if speed > float(_cfg.jog_ms):
			speed = float(_cfg.jog_ms)  # no sprint in water
			sprinting = false
		speed *= float(_cfg.wade_mult)
	speed *= load_speed_factor() * boost
	var back := float(_cfg.back_mult) if m.y > 0.0 else 1.0
	var local := Vector3(m.x * float(_cfg.strafe_mult), 0.0, m.y * back) * speed
	return local.rotated(Vector3.UP, yaw)


## Speed factor of the load ratio: 1 up to r = 1, then 1 − slope·(r − 1),
## held at its value for the top ratio beyond it.
func load_speed_factor() -> float:
	var r := clampf(load_ratio, 1.0, float(_cfg.load_max_ratio))
	return 1.0 - float(_cfg.load_slope) * (r - 1.0)


## Sprinting allowed by stamina, load (r <= 1) and carrying (none).
func can_sprint() -> bool:
	return sprint_allowed and load_ratio <= 1.0 and carry_mode == Carry.NONE


## Jumping allowed by stamina, load and carrying (not in front).
func can_jump() -> bool:
	var carry_ok := carry_mode != Carry.FRONT
	return jump_allowed and carry_ok and load_ratio <= float(_cfg.load_no_jump_ratio)


## Whether more can be picked up: below the top load ratio.
func can_pick_up() -> bool:
	return load_ratio < float(_cfg.load_max_ratio)


## Whether the capsule has room to stand up from crouching.
func can_stand() -> bool:
	var rise := float(_cfg.stand_height_m) - _shape.height
	return rise <= 0.0 or not test_move(global_transform, Vector3.UP * rise)


func _sprint_allowed(m: Vector2) -> bool:
	var ahead := Vector2(0.0, -1.0).angle_to(m.normalized())
	return absf(ahead) <= deg_to_rad(float(_cfg.sprint_cone_deg))


func _update_stance() -> void:
	if crouch and not crouched:
		crouched = true
		_set_height(float(_cfg.crouch_height_m))
	elif not crouch and crouched and can_stand():
		crouched = false
		_set_height(float(_cfg.stand_height_m))


func _set_height(h: float) -> void:
	_shape.height = h
	_collider.position = Vector3(0.0, h * 0.5, 0.0)


## Tries a step-up for motion `m`; true (offset and signal done) when it
## stepped.
func _step(m: Vector3) -> bool:
	var rise := _try_step(m)
	if rise <= 0.0:
		return false
	step_offset_m += rise + STEP_LIFT_M
	stepped.emit(rise)
	return true


## Step-up (10 §4.2) for the horizontal motion `m` of this tick: returns the
## rise when the body was moved onto a step, else 0.
func _try_step(m: Vector3) -> float:
	if m.length() < 1e-5:
		return 0.0
	var probe := m.normalized() * maxf(m.length(), STEP_PROBE_MIN_M)
	var t := global_transform
	var gap := _gap_to_edge(t, probe)
	if gap < 0.0:
		return 0.0
	var step := float(_cfg.step_m)
	var up := Vector3.UP * step
	if test_move(t, up):
		return 0.0
	if test_move(t.translated(up), probe):
		return 0.0
	var dir := probe.normalized()
	# A fast body is still a good way from the edge: look beyond the edge.
	var ahead := _shape.radius + STEP_PROBE_MIN_M + gap
	var hit := _ray_down(t.origin + up + dir * ahead, step + STEP_DOWN_EXTRA_M)
	var rise := -1.0
	if not hit.is_empty() and (hit.normal as Vector3).angle_to(Vector3.UP) <= floor_max_angle:
		rise = (hit.position as Vector3).y - t.origin.y
	if rise < STEP_RISE_MIN_M or rise > step:
		return 0.0
	global_position = t.origin + Vector3.UP * (rise + STEP_LIFT_M)
	velocity.y = 0.0
	_carry_m = ahead
	_carry_dir = dir
	return rise


## Metres the body can still move before it meets something to step on, -1 when
## nothing is ahead. Rising ground is met before what stands on it, so behind a
## slope the look goes on along its face.
func _gap_to_edge(from: Transform3D, probe: Vector3) -> float:
	var met := KinematicCollision3D.new()
	if not test_move(from, probe, met):
		return -1.0
	if _is_slope(met):
		var along := probe.slide(met.get_normal()).normalized() * probe.length()
		var higher := from.translated(Vector3.UP * STEP_RISE_MIN_M)
		if not test_move(higher, along, met) or _is_slope(met):
			return -1.0
	var way := met.get_travel()
	return Vector2(way.x, way.z).length()


## Did the body meet the face of a walkable slope? It walks up that; only an
## edge (whose contact leans like no face there) is a step.
func _is_slope(met: KinematicCollision3D) -> bool:
	var n := met.get_normal()
	if n.angle_to(Vector3.UP) > floor_max_angle:
		return false
	var from := met.get_position() + n * FACE_RAY_M
	var query := PhysicsRayQueryParameters3D.create(from, from - n * FACE_RAY_M * 2.0)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and (hit.normal as Vector3).dot(n) > FACE_DOT


## Moves the body level (no gravity, no floor snap) after a step-up until
## its axis is over the tread; ends early when the motion turns away.
func _carry_level(delta: float) -> void:
	var along := Vector3(velocity.x, 0.0, velocity.z).dot(_carry_dir)
	if along <= 0.0:
		_carry_m = 0.0
		move_and_slide()
		return
	velocity.y = 0.0
	var snap := floor_snap_length
	floor_snap_length = 0.0
	move_and_slide()
	floor_snap_length = snap
	_carry_m = maxf(0.0, _carry_m - along * delta)
	if _carry_m <= 0.0:
		apply_floor_snap()


## The hit of a ray from `from` straight down over `length` metres (not this
## body): {position, normal, ...}, or empty.
func _ray_down(from: Vector3, length: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * length)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


## Depth (metres, 0 or more) of the nearest walkable surface within the
## step height under the capsule's footprint (its axis and four rim
## points), or -1.
func _ground_below() -> float:
	if _cfg.is_empty() or not is_inside_tree() or _rising:
		return -1.0
	var best := -1.0
	var rim := _shape.radius * 0.9
	for off: Vector3 in [
		Vector3.ZERO,
		Vector3(rim, 0, 0),
		Vector3(-rim, 0, 0),
		Vector3(0, 0, rim),
		Vector3(0, 0, -rim)
	]:
		var from := global_position + off + Vector3.UP * STEP_RISE_MIN_M
		var hit := _ray_down(from, float(_cfg.step_m) + STEP_DOWN_EXTRA_M)
		if hit.is_empty() or (hit.normal as Vector3).angle_to(Vector3.UP) > floor_max_angle:
			continue
		var depth := maxf(0.0, global_position.y - (hit.position as Vector3).y)
		best = depth if best < 0.0 else minf(best, depth)
	return best


## Velocity on a slope steeper than walkable but not a wall: down the slope,
## gaining slide_ms2; the intents only steer along the contour.
func _slide_velocity(target: Vector3, delta: float) -> Vector3:
	var n := _slope_normal
	var down := (Vector3.DOWN - n * n.dot(Vector3.DOWN)).normalized()
	var along := maxf(velocity.dot(down), 0.0) + float(_cfg.slide_ms2) * delta
	var contour := n.cross(down).normalized()
	return down * along + contour * target.dot(contour) - n * SLIDE_PRESS_MS


## The normal of the last slide's contact with a slope too steep to walk: one
## the body climbs (also from the floor, up to climb_max_deg) or else one it
## slides down (up to wall_slope_deg); or zero.
func _sliding_normal() -> Vector3:
	var wall := deg_to_rad(float(_cfg.wall_slope_deg))
	var most := deg_to_rad(float(_cfg.climb_max_deg))
	var slides := Vector3.ZERO
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		var a := n.angle_to(Vector3.UP)
		if a <= floor_max_angle:
			continue
		if a <= most and _pushes_up(n):
			return n
		if a <= wall and not is_on_floor():
			slides = n
	return slides


## Do the intents push up the slope with this normal, and may the body climb:
## hands free, not crouched, not overloaded, not exhausted?
func _pushes_up(n: Vector3) -> bool:
	if carry_mode != Carry.NONE or crouched or not can_jump():
		return false
	if caves != null and caves.is_steep(global_position):
		return false
	var up := Vector2(-n.x, -n.z).normalized()
	return move.length() > 0.1 and move.normalized().rotated(-yaw).dot(up) > CLIMB_CONE


## Velocity up the slope: slower the steeper it is, reached from the speed the
## body had, so that a fall is slowed and not stopped at once.
func _climb_velocity(target: Vector3, delta: float) -> Vector3:
	var n := _slope_normal
	var up := (Vector3.UP - n * n.dot(Vector3.UP)).normalized()
	var most := deg_to_rad(float(_cfg.climb_max_deg))
	climb_steep = clampf(inverse_lerp(floor_max_angle, most, n.angle_to(Vector3.UP)), 0.0, 1.0)
	var speed := lerpf(float(_cfg.climb_ms), float(_cfg.climb_steep_ms), climb_steep)
	var contour := n.cross(up).normalized()
	var side := clampf(target.dot(contour), -speed, speed)
	var want := up * speed * move.limit_length(1.0).length() + contour * side
	var now := velocity - n * n.dot(velocity)
	return now.move_toward(want, float(_cfg.climb_accel_ms2) * delta) - n * SLIDE_PRESS_MS
