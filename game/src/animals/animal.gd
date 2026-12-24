class_name Animal
extends StaticBody3D
## One animal of the wild (14 §8): it grazes and wanders near its place,
## lifts its head when it notices the player, and runs. Hurt ones run
## slower. Killed, it lies there and can be skinned for a while. It walks on
## the terrain, slower uphill, and steers around trunks, water and slopes too
## steep for it.

## It noticed danger at `from` (its group hears it).
signal alarmed(from: Vector3)
## Its carcass was skinned; it is gone.
signal skinned

enum State { GRAZE, WALK, ALERT, FLEE, DEAD }

## Layer that only looks, swings and shots find: it blocks nobody.
const LAYER := 4
const TURN_WALK := 2.0
const TURN_FLEE := 5.0
const RUN_SHARE := 0.45
## Looks ahead for trunks and water this far (m) and often (s).
const AHEAD_M := 3.0
const LOOK_S := 0.25
## Turns it tries, smallest first, when the way is blocked (radians).
const DETOURS: Array[float] = [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4, PI]
## Rise per metre that is too steep to go up, and to jump down.
const STEEP_UP := 0.9
const STEEP_DOWN := 1.3
## Share of its speed left where it is just not too steep.
const CLIMB_SPEED := 0.5
## Half the distance between its fore and hind feet (m), and how fast its
## body follows the slope (per second).
const STANCE_M := 0.45
const PITCH_RATE := 9.0
const FALL_S := 0.5
## Slowest a hurt animal flees, as a share.
const HURT_SPEED := 0.45

var def: AnimalDef
var state := State.GRAZE
var hp := 1.0
var home := Vector3.ZERO
## Game minute it died.
var died_gmin := -1.0
var body := AnimalBody.new()
var target := ToolTarget.new()
var interactable := Interactable.new()
## Height of the ground and depth of water at an engine position.
var ground_at := func(_x: float, _z: float) -> float: return 0.0
var depth_at := func(_pos: Vector3) -> float: return 0.0

var _yaw := 0.0
var _way := 0.0
## Turned away from _way by this much, around something.
var _detour := 0.0
var _pitch := 0.0
var _speed := 0.0
var _left_s := 0.0
var _look_s := 0.0
var _danger := Vector3.ZERO
var _roll := 0.0
var _rng := RandomNumberGenerator.new()
var _shape := CollisionShape3D.new()


func setup(animal: AnimalDef, look: Dictionary, seed_value: int) -> void:
	def = animal
	hp = float(def.hp)
	_rng.seed = seed_value
	var size := _rng.randf_range(0.9, 1.1)
	body.setup(look, _rng.randf_range(0.85, 1.12))
	body.scale = Vector3.ONE * size
	add_child(body)
	collision_layer = 1 << (LAYER - 1)
	collision_mask = 0
	var box: Array = look.box
	var b := BoxShape3D.new()
	b.size = Vector3(float(box[0]), float(box[1]), float(box[2])) * size
	_shape.shape = b
	_shape.position.y = b.size.y * 0.5
	add_child(_shape)
	target.tool_class = ToolUse.HUNT
	target.struck.connect(func(power: float, from: Vector3) -> void: hurt(power, from))
	add_child(target)
	interactable.name_key = def.name_key
	interactable.primary_key = "prompt.skin"
	interactable.priority = Interactable.PRIORITY_ITEM
	interactable.enabled = false
	add_child(interactable)
	_yaw = _rng.randf() * TAU
	_way = _yaw
	_left_s = _rng.randf_range(1.0, 6.0)


## A thrown or shot item hit it (as thrown items hit anything).
func take_impact(damage: float, item: WorldItem) -> void:
	hurt(damage, item.global_position if item != null else global_position)


## Loses `damage`; it runs from `from`, or dies.
func hurt(damage: float, from: Vector3) -> void:
	if state == State.DEAD or damage <= 0.0:
		return
	hp -= damage
	if hp <= 0.0:
		_die()
		return
	scare(from)


## Runs from `from`; its group is told.
func scare(from: Vector3) -> void:
	if state == State.DEAD:
		return
	var was := state
	_danger = from
	state = State.FLEE
	_left_s = _rng.randf_range(4.0, 7.0)
	if was != State.FLEE:
		alarmed.emit(from)


## The middle of its body, global.
func middle() -> Vector3:
	return body.global_position + Vector3.UP * 0.1


## The player's hand skins the carcass (called by the reach at its end).
func gather() -> void:
	if state == State.DEAD and not is_queued_for_deletion():
		skinned.emit()
		queue_free()


## Notices something at `from` that is `share` (0..1) into its senses: it
## stops and looks, and runs when that is close.
func notice(from: Vector3, share: float) -> void:
	if state == State.DEAD or state == State.FLEE:
		return
	_danger = from
	if share > 0.5:
		scare(from)
	elif state != State.ALERT:
		state = State.ALERT
		_left_s = _rng.randf_range(0.8, 2.0)


func _die() -> void:
	state = State.DEAD
	_speed = 0.0
	_left_s = 0.0
	target.queue_free()
	target = null
	interactable.enabled = true


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		_lie(delta)
		return
	_left_s -= delta
	match state:
		State.GRAZE, State.WALK:
			if _left_s <= 0.0:
				_choose()
		State.ALERT:
			_way = _heading(_danger - global_position)
			if _left_s <= 0.0:
				# it made up its mind: away, or back to the grass
				if global_position.distance_to(_danger) < def.sense_m * 0.8:
					scare(_danger)
				else:
					_choose()
		State.FLEE:
			_way = _heading(global_position - _danger) + sin(_left_s * 2.3) * 0.5
			if _left_s <= 0.0:
				home = global_position
				_choose()
	_look_s -= delta
	if _look_s <= 0.0 and _speed > 0.1:
		_look_s = LOOK_S
		_avoid()
	_walk(delta)


## What it does next: mostly it stands and eats.
func _choose() -> void:
	if _rng.randf() < 0.6:
		state = State.GRAZE
		_left_s = _rng.randf_range(4.0, 12.0)
		return
	state = State.WALK
	_left_s = _rng.randf_range(2.0, 6.0)
	_way = _yaw + _rng.randf_range(-1.4, 1.4)
	if global_position.distance_to(home) > 15.0:
		_way = _heading(home - global_position)


func goal_speed() -> float:
	match state:
		State.WALK:
			return def.walk_ms
		State.FLEE:
			return def.flee_ms * lerpf(HURT_SPEED, 1.0, clampf(hp / float(def.hp), 0.0, 1.0))
	return 0.0


func _walk(delta: float) -> void:
	var goal := goal_speed()
	_speed = move_toward(_speed, goal, delta * (maxf(def.flee_ms, 2.0) * 1.6))
	var turn := TURN_FLEE if state == State.FLEE else TURN_WALK
	_yaw = rotate_toward(_yaw, _way + _detour, turn * delta)
	var ahead := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var here := global_position
	var slope := _rise(here - ahead * STANCE_M, here + ahead * STANCE_M)
	var at := here + ahead * _speed * climb_share(slope) * delta
	at.y = ground_at.call(at.x, at.z)
	# lies along the slope between its feet
	_pitch = lerpf(_pitch, atan(slope), 1.0 - exp(-PITCH_RATE * delta))
	var frame := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	global_transform = Transform3D(frame, at)
	body.graze = 1.0 if state == State.GRAZE else 0.0
	body.move(delta, _speed, lerpf(def.walk_ms, def.flee_ms, RUN_SHARE))


## Its speed as a share on ground that rises by `slope` per metre.
static func climb_share(slope: float) -> float:
	return lerpf(1.0, CLIMB_SPEED, clampf(slope / STEEP_UP, 0.0, 1.0))


## How much the ground rises per metre from `from` to `to`.
func _rise(from: Vector3, to: Vector3) -> float:
	var far := Vector2(to.x - from.x, to.z - from.z).length()
	return (float(ground_at.call(to.x, to.z)) - float(ground_at.call(from.x, from.z))) / far


## Finds the smallest turn past a trunk, a wall, water or a steep slope.
func _avoid() -> void:
	# keeps to the side it has chosen
	var side := -1.0 if _detour < 0.0 else 1.0
	for turn in DETOURS:
		if _is_free(_way + turn * side):
			_detour = turn * side
			return


func _is_free(yaw: float) -> bool:
	var ahead := Vector3(-sin(yaw), 0.0, -cos(yaw))
	for share: float in [0.4, 1.0]:
		var to := global_position + ahead * AHEAD_M * share
		var rise := _rise(global_position, to)
		if rise > STEEP_UP or rise < -STEEP_DOWN:
			return false
		to.y = ground_at.call(to.x, to.z)
		if float(depth_at.call(to)) > 0.15:
			return false
	var eye := global_position + Vector3.UP * 0.4
	var ray := PhysicsRayQueryParameters3D.create(
		eye, eye + (ahead + Vector3.UP * _rise(global_position, global_position + ahead)) * AHEAD_M
	)
	ray.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or absf((hit.normal as Vector3).y) >= 0.7


## Falls on its side.
func _lie(delta: float) -> void:
	if _roll >= 1.0:
		return
	_roll = minf(_roll + delta / FALL_S, 1.0)
	var half := (_shape.shape as BoxShape3D).size.x * 0.5
	body.rotation.z = _roll * _roll * PI * 0.5
	body.position.y = half * _roll
	body.move(delta, 0.0, 1.0)


static func _heading(way: Vector3) -> float:
	return atan2(-way.x, -way.z)
