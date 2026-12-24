class_name Shelter
extends RefCounted
## How much of a shelter a place is (16 §7): roofed when something solid is
## overhead, walled by the share of rays around it that meet a wall. Inside a
## tent the tent's own values count. Numbers: the "shelter" tuning.

const KEYS: Array[String] = ["roof_m", "wall_m", "rays", "open_share", "layers", "kind"]
## The body or piece hit says what it is made of with this metadata.
const KIND_META := &"shelter_kind"
## A body with this metadata set to true (an open door) shelters nothing.
const AJAR_META := &"shelter_ajar"
## Real seconds an answer holds, unless the place moved on by MOVED_M.
const HOLD_S := 0.5
const MOVED_M := 0.5
## Height of a chest over the feet, where the rays start (m): over the sill
## of a window, so that an open one lets the wind in.
const CHEST_M := 1.25

## Tents and the like: Callable(pos) -> [kind, enclosure], or [] outside.
var inside_of: Callable = func(_pos: Vector3) -> Array: return []

var _cfg := {}
var _world: World3D
var _last := ["", 0.0]
var _last_at := Vector3.INF
var _last_ms := 0


func setup(cfg: Dictionary, world: World3D) -> void:
	_cfg = cfg if cfg.has_all(KEYS) else {}
	_world = world


## [kind, enclosure 0..1] for feet at `pos`; the kind is "" without a roof.
func at(pos: Vector3) -> Array:
	var now := Time.get_ticks_msec()
	if now - _last_ms < HOLD_S * 1000.0 and pos.distance_to(_last_at) < MOVED_M:
		return _last
	_last_ms = now
	_last_at = pos
	_last = look(pos)
	return _last


func look(pos: Vector3) -> Array:
	var tent: Array = inside_of.call(pos)
	if not tent.is_empty():
		return tent
	if _cfg.is_empty() or _world == null:
		return ["", 0.0]
	var chest := pos + Vector3.UP * CHEST_M
	var kinds := {}
	var roofed := _hit(chest, Vector3.UP * float(_cfg.roof_m), kinds)
	var rays := int(_cfg.rays)
	var walls := 0
	for i in rays:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / rays)
		walls += int(_hit(chest, way * float(_cfg.wall_m), kinds))
	var share := float(walls) / rays
	if not roofed:
		return ["", share * float(_cfg.open_share)]
	return [_most(kinds), share]


## Whether a ray from `from` along `way` meets a wall or a roof; counts what
## it is made of in `kinds`.
func _hit(from: Vector3, way: Vector3, kinds: Dictionary) -> bool:
	var mask := 0
	for layer: float in _cfg.layers:
		mask |= 1 << (int(layer) - 1)
	var q := PhysicsRayQueryParameters3D.create(from, from + way, mask)
	var hit := _world.direct_space_state.intersect_ray(q)
	while not hit.is_empty() and (hit.collider as Object).get_meta(AJAR_META, false):
		q.exclude = q.exclude + [hit.rid]
		hit = _world.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	var kind := String((hit.collider as Object).get_meta(KIND_META, _cfg.kind))
	kinds[kind] = int(kinds.get(kind, 0)) + 1
	return true


static func _most(kinds: Dictionary) -> String:
	var out := ""
	for k: String in kinds:
		if out == "" or kinds[k] > kinds[out]:
			out = k
	return out
