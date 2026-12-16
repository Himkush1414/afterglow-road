class_name FireSpread
extends Node
## Fire spread (09 §6). Each fire reaches spread_radius_m[heat level]; a
## fire type with "ring_m" (a stone ring) is limited to that while the
## effective wind at the fire is at most ring_wind_ms. Every frame a
## burnable whose nearest point is inside some fire's reach gathers the
## frame's real seconds of exposure with the rain load at its own position
## and is lit once ready (Burnable.expose); outside every reach its
## exposure starts again from 0. At most spread_region_cap objects burn
## in one region: a ready object over the cap waits, still ready, and is
## lit once one there has burnt out. A burning object reaches its
## neighbours by its own heat level (no ring), from the nearest point of
## its box; it is moved on to burnt when its time is up and stops
## spreading, and `scorched` reports the mark it leaves. A ground flame
## (GroundFlame) reaches its own reach_m until its end. Sparks: every
## spark_every_gmin game minutes each open fire (a type without
## "enclosed") at spark_level or above in an effective
## wind above spark_wind_ms rolls spark_chance(); on success one idle
## burnable within spark_range_m inside the spark_cone_deg cone downwind
## of it is lit, if its region is under the cap (else the spark is lost).
## Numbers: the "fire" tuning group.

## A burning object burned away: a scorch mark at global point `at` (the
## bottom centre of its box) with radius `r` metres (half its larger
## horizontal side).
signal scorched(at: Vector3, r: float)

const KEYS: Array[String] = [
	"types",
	"spread_radius_m",
	"ring_wind_ms",
	"spread_region_cap",
	"spark_level",
	"spark_wind_ms",
	"spark_wind_span_ms",
	"spark_every_gmin",
	"spark_chance",
	"spark_range_m",
	"spark_cone_deg",
]

## Game minute now.
var clock_now: Callable = func() -> float: return 0.0
## [wind direction (Vector3), effective wind m/s, rain load] at a global
## position (as FirePlace.weather_at).
var weather_at: Callable = func(_pos: Vector3) -> Array: return [Vector3.ZERO, 0.0, 0.0]
## World region of a global position (as WorldData.region_of).
var region_of: Callable = func(_pos: Vector3) -> Vector2i: return Vector2i.ZERO
var errors: PackedStringArray = []

var _cfg := {}
## Spark check last seen (floor of game minute / spark_every_gmin); -1
## until the first step.
var _spark_check := -1


## Uses the "fire" tuning group; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("fire spread: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	return true


## Reach (m) of a fire of type `kind` at heat `level` with effective wind
## `w_eff` m/s at the fire.
func radius_m(kind: String, level: int, w_eff: float) -> float:
	var radii: Array = _cfg.spread_radius_m
	if radii.is_empty():
		return 0.0
	var r := float(radii[clampi(level, 0, radii.size() - 1)])
	var type: Dictionary = (_cfg.types as Dictionary).get(kind, {})
	if type.has("ring_m") and w_eff <= float(_cfg.ring_wind_ms):
		r = minf(r, float(type.ring_m))
	return r


## Chance that one spark check of a fire in effective wind `w_eff` m/s
## lights something.
func spark_chance(w_eff: float) -> float:
	var over := (w_eff - float(_cfg.spark_wind_ms)) / float(_cfg.spark_wind_span_ms)
	return clampf(float(_cfg.spark_chance) * over, 0.0, 1.0)


## [bottom centre of `b`'s box (global), half its larger horizontal side].
func _scorch_of(b: Burnable) -> Array:
	return [b.global_transform * Vector3(0.0, -b.size.y * 0.5, 0.0), maxf(b.size.x, b.size.z) * 0.5]


## One step of `dt` real seconds: `fires` (FireSource) and the ground
## `flames` (GroundFlame, moved on to now first) reach `burnables`
## (Burnable), all in the tree.
func step(dt: float, fires: Array, burnables: Array, flames: Array = []) -> void:
	if _cfg.is_empty():
		return
	var now := float(clock_now.call())
	var reach: Array = []  # [source (FireSource or Burnable), radius]
	for f: FireSource in fires:
		var w: Array = weather_at.call(f.global_position)
		var r := radius_m(f.kind, f.heat_level(), float(w[1]))
		if r > 0.0:
			reach.append([f, r])
	for g: GroundFlame in flames:
		g.advance_to(now)
		if g.burning and g.is_inside_tree() and g.reach_m > 0.0:
			reach.append([g, g.reach_m])
	var cap := int(_cfg.spread_region_cap)
	var burning := {}  # region -> objects burning there
	for b: Burnable in burnables:
		if b.state != Burnable.State.BURNING:
			continue
		var mark := _scorch_of(b) if now >= b.ends_gmin else []  # before `burnt` runs
		b.advance_to(now)
		if b.state != Burnable.State.BURNING:
			if not mark.is_empty():
				scorched.emit(mark[0], mark[1])
			continue
		var at: Vector2i = region_of.call(b.global_position)
		burning[at] = int(burning.get(at, 0)) + 1
		var r := radius_m("", b.heat_level(), 0.0)
		if r > 0.0:
			reach.append([b, r])
	for b: Burnable in burnables:
		if b.state != Burnable.State.IDLE or not b.can_burn():
			continue
		var inside := false
		for s: Array in reach:
			if _gap(s[0], b) < float(s[1]):
				inside = true
				break
		if not inside:
			b.exposure_s = 0.0
			continue
		var w: Array = weather_at.call(b.global_position)
		if not b.expose(dt, float(w[2])):
			continue
		var region: Vector2i = region_of.call(b.global_position)
		if int(burning.get(region, 0)) < cap and b.ignite(now):
			burning[region] = int(burning.get(region, 0)) + 1
	var check := floori(now / float(_cfg.spark_every_gmin))
	if _spark_check >= 0 and check > _spark_check:
		for f: FireSource in fires:
			_spark(f, check, now, burnables, burning)
	_spark_check = check


## One spark check (number `check`) of fire `f`.
func _spark(f: FireSource, check: int, now: float, burnables: Array, burning: Dictionary) -> void:
	var type: Dictionary = (_cfg.types as Dictionary).get(f.kind, {})
	if bool(type.get("enclosed", false)) or f.heat_level() < int(_cfg.spark_level):
		return
	var pos := f.global_position
	var w: Array = weather_at.call(pos)
	var p := spark_chance(float(w[1]))
	if p <= 0.0:
		return
	var rng := Rng.for_save_key(hash([Vector3i(pos.round()), check]))
	if rng.randf() >= p:
		return
	var down: Vector3 = w[0]
	down.y = 0.0
	var half := deg_to_rad(float(_cfg.spark_cone_deg) * 0.5)
	var range_m := float(_cfg.spark_range_m)
	var cap := int(_cfg.spread_region_cap)
	var hits: Array[Burnable] = []
	for b: Burnable in burnables:
		if b.state != Burnable.State.IDLE or not b.can_burn():
			continue
		var to := b.closest_point(pos) - pos
		if to.length() > range_m:
			continue
		to.y = 0.0
		if to.length() > 1e-4 and down.length() > 1e-4 and to.angle_to(down) > half:
			continue
		hits.append(b)
	if hits.is_empty():
		return
	var hit := hits[rng.randi_range(0, hits.size() - 1)]
	var region: Vector2i = region_of.call(hit.global_position)
	if int(burning.get(region, 0)) < cap and hit.ignite(now):
		burning[region] = int(burning.get(region, 0)) + 1


## Distance from a source (a fire's centre, or the nearest point of a
## burning object's box) to the nearest point of `b`.
static func _gap(source: Node3D, b: Burnable) -> float:
	var p := source.global_position
	if source is Burnable:
		p = (source as Burnable).closest_point(b.global_position)
	return b.distance_to(p)


func _process(delta: float) -> void:
	var t := get_tree()
	step(
		delta,
		t.get_nodes_in_group(FireSource.GROUP),
		t.get_nodes_in_group(Burnable.GROUP),
		t.get_nodes_in_group(GroundFlame.GROUP)
	)
