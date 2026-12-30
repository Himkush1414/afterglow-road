class_name Animals
extends Node3D
## The animals around the player (14 §8): kinds that are about at this hour
## appear on their ground, out of sight, up to a number of each, and are gone
## when far away. They notice the player by distance, less when crouched and
## more when sprinting, by its smell when the wind blows from it to them, and
## shots that land near them. Nothing is saved.
## Numbers: the "animals" tuning.

const KEYS: Array[String] = [
	"near_m",
	"far_m",
	"gone_m",
	"tries_s",
	"crouch_mult",
	"sprint_mult",
	"shot_scare_m",
	"carcass_gmin",
	"kinds"
]

var errors: PackedStringArray = []
var phone := OS.has_feature("mobile")
var layer_at := func(_pos: Vector3) -> StringName: return &""
var depth_at := func(_pos: Vector3) -> float: return 0.0
var ground_at := func(_x: float, _z: float) -> float: return 0.0
var minute_now := func() -> float: return 0.0
## The wind (m/s) at an engine position.
var wind_at := func(_pos: Vector3) -> Vector3: return Vector3.ZERO

var _cfg := {}
var _wait_s := 0.0
var _rng := RandomNumberGenerator.new()


func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("animals: missing %s" % key)
	if errors.is_empty():
		for id: String in cfg.kinds:
			if ContentDB.animal(StringName(id)) == null:
				errors.append("animals: no animal %s" % id)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


func list() -> Array[Animal]:
	var out: Array[Animal] = []
	for c in get_children():
		if c is Animal and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Whether `def` is about at `hour`.
static func is_about(def: AnimalDef, hour: float) -> bool:
	for h in def.active_hours:
		if h.x < h.y and hour >= h.x and hour < h.y:
			return true
		if h.x >= h.y and (hour >= h.x or hour < h.y):
			return true
	return false


## Looks after them by `delta`: `eye` and `look` are the player's, `pace` how
## well they are noticed (1 walking).
func step(delta: float, eye: Vector3, look: Vector3, pace: float) -> void:
	if _cfg.is_empty():
		return
	var gone := float(_cfg.gone_m)
	for a in list():
		var d := a.global_position.distance_to(eye)
		if a.state == Animal.State.DEAD:
			if a.died_gmin < 0.0:
				a.died_gmin = minute_now.call()
			if float(minute_now.call()) > a.died_gmin + float(_cfg.carcass_gmin):
				a.queue_free()
		elif d > gone:
			a.queue_free()
		else:
			var far := a.def.sense_m * pace
			if _cfg.has("scent"):
				far = maxf(
					far, scent_m(a.def, a.global_position - eye, wind_at.call(eye), _cfg.scent)
				)
			if d < far:
				a.notice(eye, 1.0 - d / far)
	_wait_s -= delta
	if _wait_s <= 0.0:
		_wait_s = float(_cfg.tries_s)
		for id: String in _cfg.kinds:
			_try(ContentDB.animal(StringName(id)), _cfg.kinds[id], eye, look)


## How far off a `def` standing `way` from the player smells it in `wind`: 0
## outside the cone the wind carries the smell in, or in still air. Being
## quiet does not help. `cfg`: the "scent" numbers.
static func scent_m(def: AnimalDef, way: Vector3, wind: Vector3, cfg: Dictionary) -> float:
	var over := Vector2(way.x, way.z)
	var air := Vector2(wind.x, wind.z)
	if (
		air.length() < float(cfg.from_ms)
		or absf(over.angle_to(air)) > deg_to_rad(float(cfg.cone_deg))
	):
		return 0.0
	return def.sense_m * float(cfg.range_mult)


## Animals within shot_scare_m of `at` run.
func shot_landed(at: Vector3) -> void:
	frighten(at, float(_cfg.shot_scare_m))


## Animals within `reach_m` of `at` run from it.
func frighten(at: Vector3, reach_m: float) -> void:
	for a in list():
		if a.global_position.distance_to(at) < reach_m:
			a.scare(at)


## One try at a new group of `def`: a place in the ring around the player
## and behind or far enough, on its ground and dry.
func _try(def: AnimalDef, kind: Dictionary, eye: Vector3, look: Vector3) -> void:
	var most := def.max_active_phone if phone else def.max_active_desktop
	var here := list().filter(
		func(a: Animal) -> bool: return a.def == def and a.state != Animal.State.DEAD
	)
	var group: Array = kind.group
	if here.size() + int(group[0]) > most:
		return
	if not is_about(def, fmod(float(minute_now.call()), 1440.0) / 60.0):
		return
	var angle := _rng.randf() * TAU
	var far := _rng.randf_range(float(_cfg.near_m), float(_cfg.far_m))
	var way := Vector3(sin(angle), 0.0, cos(angle))
	if way.dot(look) > 0.35 and far < float(_cfg.far_m) * 0.8:
		return
	var at := eye + way * far
	at.y = ground_at.call(at.x, at.z)
	if not String(layer_at.call(at)) in (kind.layers as Array) or float(depth_at.call(at)) > 0.0:
		return
	var n := mini(_rng.randi_range(int(group[0]), int(group[1])), most - here.size())
	var herd: Array[Animal] = []
	for i in n:
		var by := Vector3(_rng.randf_range(-4, 4), 0.0, _rng.randf_range(-4, 4)) * minf(i, 1.0)
		herd.append(add(def, kind.look, at + by))
	for a in herd:
		for b in herd:
			if a != b:
				a.alarmed.connect(b.scare)


## A new animal at `at` (on the ground there).
func add(def: AnimalDef, look: Dictionary, at: Vector3) -> Animal:
	var a := Animal.new()
	a.ground_at = ground_at
	a.depth_at = depth_at
	a.setup(def, look, _rng.randi())
	a.position = Vector3(at.x, ground_at.call(at.x, at.z), at.z)
	a.home = a.position
	add_child(a)
	return a
