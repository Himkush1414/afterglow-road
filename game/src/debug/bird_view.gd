class_name BirdView
extends Camera3D
## A camera high over the land that looks down on a point, for judging how a
## place looks from above. The move intents push the point over the ground,
## looking turns and tilts the camera around it, near and far change its
## distance. The point follows the terrain.

const NEAR_M := 12.0
const FAR_M := 2500.0
const TILT_MIN := deg_to_rad(8.0)
const TILT_MAX := deg_to_rad(89.0)
const RAD_PER_PX := 0.003
## Share of the distance the point moves in a second.
const PUSH := 0.7
const FASTER := 3.0
const CLEAR_M := 2.0

## The point looked at, on the ground (engine position).
var focus := Vector3.ZERO
var away_m := 140.0
## Heading in radians as PlayerCamera.yaw, and how steeply it looks down.
var turn := 0.0
var tilt := deg_to_rad(50.0)
## Height of the ground at engine x, z.
var ground := Callable()


func _init() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = PlayerCamera.PROCESS_PRIORITY
	near = 0.5
	set_process(false)


## Looks from now on at `at`, in direction `yaw`, with the lens of `like`.
func begin(at: Vector3, yaw: float, like: Camera3D) -> void:
	focus = at
	turn = yaw
	far = maxf(like.far, FAR_M * 4.0)
	environment = like.environment
	attributes = like.attributes
	set_process(true)
	place()
	make_current()


func end(back: Camera3D) -> void:
	set_process(false)
	back.make_current()


## Nearer for steps below 0, farther above it.
func zoom(steps: float) -> void:
	away_m = clampf(away_m * pow(1.15, steps), NEAR_M, FAR_M)


## Turns by a mouse way in pixels.
func look(px: Vector2) -> void:
	turn = wrapf(turn - px.x * RAD_PER_PX, -PI, PI)
	tilt = clampf(tilt + px.y * RAD_PER_PX, TILT_MIN, TILT_MAX)


## Moves the point by `move` (as InputRouter.move_vector) for `delta` seconds.
func push(move: Vector2, delta: float, faster := false) -> void:
	var speed := away_m * PUSH * (FASTER if faster else 1.0)
	focus += Vector3(move.x, 0.0, move.y).rotated(Vector3.UP, turn) * speed * delta


func _process(delta: float) -> void:
	look(InputRouter.consume_look_delta())
	push(InputRouter.move_vector(), delta, Input.is_action_pressed(&"sprint"))
	place()


## Puts the camera where it belongs, never under the ground.
func place() -> void:
	if ground.is_valid():
		focus.y = float(ground.call(focus.x, focus.z))
	var view := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, -tilt)
	var at := focus + view.z * away_m
	if ground.is_valid():
		at.y = maxf(at.y, float(ground.call(at.x, at.z)) + CLEAR_M)
	global_transform = Transform3D(view, at)
