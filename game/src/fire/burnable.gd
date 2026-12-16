class_name Burnable
extends Node3D
## A thing that can catch fire (09 §6), placed on the object it burns with
## `size` the object's box (centred on this node). Its material decides
## whether it burns at all (flammable with an ignite time). Inside a fire's
## spread radius it gains exposure in real seconds and is ready to ignite at
## ignite_s × (1 + burn_rain_mult × rain load). Lit, it burns as a
## "burning object" for mass × burn_gmin_per_kg game minutes at
## burn_levels[0] below burn_heavy_kg, else burn_levels[1], then reports
## `burnt` with charcoal: one piece with chance burn_char_chance (seeded by
## `uid`) for a material in burn_char_materials over burn_char_min_kg.
## Numbers: the material data and the "fire" tuning group.

## The object burned away; `charcoal` pieces are left (0 or 1).
signal burnt(charcoal: int)

enum State { IDLE, BURNING, BURNT }

const KEYS: Array[String] = [
	"burn_rain_mult",
	"burn_heavy_kg",
	"burn_levels",
	"burn_char_chance",
	"burn_char_min_kg",
	"burn_char_materials",
]
## Node group every burnable joins.
const GROUP := &"burnables"

## The object's box in this node's space, centred on it (metres).
@export var size := Vector3.ONE
## Dynamic or static id of the object; seeds the charcoal roll.
@export var uid := 0

var material: MaterialDef
var mass_kg := 0.0
var state := State.IDLE
## Real seconds of exposure gathered so far.
var exposure_s := 0.0
## Game minute the burning ends.
var ends_gmin := 0.0
var errors: PackedStringArray = []

var _cfg := {}


## Uses `mat`, `mass` (kg) and the "fire" tuning `cfg`; false with `errors`.
func setup(mat: MaterialDef, mass: float, cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("burnable: missing %s" % key)
	if mat == null:
		errors.append("burnable: no material")
	if not errors.is_empty():
		return false
	material = mat
	mass_kg = mass
	_cfg = cfg
	return true


func _enter_tree() -> void:
	add_to_group(GROUP)


## Whether it can catch fire at all.
func can_burn() -> bool:
	return material != null and material.flammable and material.ignite_s > 0.0


## Real seconds of exposure it needs under rain load `rain_load` (0..1:
## intensity × its rain exposure); INF when it cannot burn.
func ignite_after_s(rain_load: float) -> float:
	if not can_burn():
		return INF
	return material.ignite_s * (1.0 + float(_cfg.burn_rain_mult) * maxf(rain_load, 0.0))


## Adds `dt` real seconds of exposure under `rain_load`; true when it is
## ready to ignite (it does not ignite by itself: the spread decides).
func expose(dt: float, rain_load: float) -> bool:
	if state != State.IDLE or not can_burn():
		return false
	exposure_s += dt
	return exposure_s >= ignite_after_s(rain_load)


## Sets it burning from game minute `now`; false when it cannot.
func ignite(now: float) -> bool:
	if state != State.IDLE or not can_burn():
		return false
	state = State.BURNING
	ends_gmin = now + mass_kg * material.burn_gmin_per_kg
	return true


## Sets it burning until game minute `ends` again (a loaded save); false
## when it cannot.
func resume(ends: float) -> bool:
	if state != State.IDLE or not can_burn():
		return false
	state = State.BURNING
	ends_gmin = ends
	return true


## Heat level while burning (0 otherwise).
func heat_level() -> int:
	if state != State.BURNING:
		return 0
	var levels: Array = _cfg.burn_levels
	return int(levels[0] if mass_kg < float(_cfg.burn_heavy_kg) else levels[1])


## Moves to game minute `now`: a burning object that has reached its end
## is gone (emits `burnt` once).
func advance_to(now: float) -> void:
	if state != State.BURNING or now < ends_gmin:
		return
	state = State.BURNT
	burnt.emit(charcoal())


## Charcoal it leaves when gone: 0 or 1 (seeded by `uid`).
func charcoal() -> int:
	if not (_cfg.burn_char_materials as Array).has(str(material.id)):
		return 0
	if mass_kg <= float(_cfg.burn_char_min_kg):
		return 0
	return 1 if Rng.for_key(uid).randf() < float(_cfg.burn_char_chance) else 0


## Distance from global point `p` to the nearest point of its box.
func distance_to(p: Vector3) -> float:
	return closest_point(p).distance_to(p)


## The point of its box (global) nearest to global point `p`.
func closest_point(p: Vector3) -> Vector3:
	var half := size * 0.5
	return global_transform * (global_transform.affine_inverse() * p).clamp(-half, half)
