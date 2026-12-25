class_name Projectile
extends Node3D
## One item in flight from a weapon: it falls and slows on the way, points
## where it goes, and ends at the first thing it meets. Things that can be
## hurt take the damage left at that speed (take_impact, as for thrown
## items). Pointed items stick there and can be pulled out again, unless
## they break; others drop on. A thing with "turns_hz" (a throwing axe) turns
## over on the way and sticks with its "edge" (a point of the item) in what it
## met. Numbers: the item's "flight" object.

## It met `target` (null: it only came down) at `at` with `damage`.
signal ended(at: Vector3, target: Node, damage: float)

const GRAVITY := 9.81
## Longest flight (s); what is still in the air then comes down there.
const LIFE_S := 8.0
## How much of its speed an item that does not stick keeps.
const BOUNCE := 0.2
## How far a stuck axe leans back from square to its way (radians).
const STUCK_LEAN := 0.35

## Places the loose item left behind (WorldItem, transform).
var place_item := Callable()
## Bodies it passes: the one who shot.
var exclude: Array[RID] = []
## Height of a water surface at a position, and the depth there; without
## water it flies on.
var water: Object = null
var velocity := Vector3.ZERO

var _stack: ItemStack
var _flight := {}
var _damage := 0.0
var _full_ms := 1.0
var _dropped_gmin := 0.0
var _age := 0.0
var _look := Node3D.new()


## One `stack` that leaves `from` at `start_velocity`; it does `damage` at
## `full_ms` and less when slower. `gmin`: the game minute now.
func setup(
	stack: ItemStack,
	from: Vector3,
	start_velocity: Vector3,
	damage: float,
	full_ms: float,
	gmin: float
) -> void:
	_stack = stack
	_flight = stack.def.flight
	_damage = damage
	_full_ms = maxf(full_ms, 0.1)
	_dropped_gmin = gmin
	velocity = start_velocity
	position = from
	var visual := WorldItem.visual_of(stack.def)
	_look.add_child(visual)
	add_child(_look)
	_look.basis = _facing()


## The frame of a pointed item (its +Y ahead) that flies along `v`.
static func heading(v: Vector3) -> Basis:
	if v.length_squared() < 1e-6:
		return Basis.IDENTITY
	return Basis(Quaternion(Vector3.UP, v.normalized()))


## The frame of an item that flies along `v` with its edge (+X) ahead, turned
## over by `turn` radians, top first.
static func rolling(v: Vector3, turn: float) -> Basis:
	var x := v.normalized() if v.length_squared() > 1e-6 else Vector3.FORWARD
	var side := x.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-6 else Vector3.RIGHT
	return Basis(x, side.cross(x), side) * Basis(Vector3.BACK, -turn)


func _facing() -> Basis:
	var hz := float(_flight.get("turns_hz", 0.0))
	return rolling(velocity, TAU * hz * _age) if hz > 0.0 else heading(velocity)


## The velocity `v` after `delta` seconds: gravity, and the air by `drag`.
static func fly(v: Vector3, drag: float, delta: float) -> Vector3:
	v.y -= GRAVITY * delta
	return v / (1.0 + drag * v.length() * delta)


## Damage left at speed `ms`.
func damage_at(ms: float) -> float:
	return _damage * minf(ms / _full_ms, 1.0)


func _physics_process(delta: float) -> void:
	_age += delta
	var from := global_position
	var before := velocity
	velocity = fly(velocity, float(_flight.get("drag", 0.0)), delta)
	var to := from + (before + velocity) * 0.5 * delta
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		_meet(hit)
		return
	if water != null and float(water.call(&"depth_at", to)) > 0.0:
		if to.y < float(water.call(&"surface_y", to)):
			velocity *= 0.1
			_leave(to, true, null)
			return
	global_position = to
	_look.basis = _facing()
	if _age > LIFE_S:
		_leave(to, true, null)


func _meet(hit: Dictionary) -> void:
	var target := hit.collider as Node
	var damage := damage_at(velocity.length())
	var alive := target.has_method(&"take_impact")
	var at: Vector3 = hit.position
	# a stuck point leaves its shaft out of what it hit
	var depth := float(_flight.get("depth_m", 0.0))
	if _flight.has("edge"):
		var edge: Array = _flight.edge
		_look.basis = rolling(velocity, STUCK_LEAN)
		at += velocity.normalized() * depth
		at -= _look.basis * Vector3(float(edge[0]), float(edge[1]), float(edge[2]))
	else:
		at += velocity.normalized() * (depth - float(_flight.get("point_m", 0.0)))
	velocity = velocity.bounce(hit.normal) * BOUNCE
	var left := _leave(at, alive or not bool(_flight.get("sticks", false)), target)
	if alive:
		target.call(&"take_impact", damage, left)
	ended.emit(hit.position, target, damage)


## Ends the flight at `at`: the item lies or sticks there, or it is broken.
func _leave(at: Vector3, loose: bool, target: Node) -> WorldItem:
	set_physics_process(false)
	queue_free()
	if target != null and randf() < float(_flight.get("break_chance", 0.0)):
		return null
	if not place_item.is_valid():
		return null
	var w := WorldItem.new()
	w.setup(_stack)
	w.by_player = true
	w.dropped_gmin = _dropped_gmin
	place_item.call(w, Transform3D(_look.basis, at))
	if is_instance_valid(w):
		w.freeze = not loose
		w.linear_velocity = velocity
	return w
