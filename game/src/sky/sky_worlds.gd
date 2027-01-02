class_name SkyWorlds
extends RefCounted
## Planets and moons in the sky ("worlds" of the sky tuning). Each goes round
## us on its own path in its own time, so that it stands elsewhere among the
## stars every night; its phase follows from where the sun is. A world with
## "round" goes round another one instead, before it and behind it.

## As many as the shader has room for.
const MOST := 12
## Light of a high sun on the land.
const SUN_LUX := 96000.0
const KINDS := {"gas": 1.0, "rock": 0.0}

var errors: PackedStringArray = []

var _clock: GameClock
var _list: Array = []
var _axes := {}
## Where each world was shown last: id -> Vector4.
var _shown := {}
var _order: Array[String] = []


## Takes the clock and the "worlds" tuning, and gives `material` what never
## changes. False when there is nothing to show.
func setup(clock: GameClock, cfg: Dictionary, material: ShaderMaterial) -> bool:
	_clock = clock
	_list = cfg.get("list", [])
	_shown.clear()
	_axes.clear()
	_order.clear()
	errors.clear()
	material.set_shader_parameter("world_count", 0)
	if _list.is_empty():
		return false
	if _list.size() > MOST:
		errors.append("worlds: %d, but at most %d can be shown" % [_list.size(), MOST])
		_list = _list.slice(0, MOST)
	var pictures := [["world_faces", "faces"], ["world_rings", "rings"]]
	if cfg.has("large"):
		pictures.append(["world_large", "large"])
	for pair: Array in pictures:
		var tex: Texture = null
		if ResourceLoader.exists(ContentDB.root + "/" + cfg[pair[1]]):
			tex = load(ContentDB.root + "/" + cfg[pair[1]])
		if tex == null:
			errors.append("worlds: no picture '%s'" % cfg[pair[1]])
			return false
		material.set_shader_parameter(pair[0], tex)
		if pair[1] == "large":
			material.set_shader_parameter(
				"world_large_across", float((tex as TextureLayered).get_width())
			)
	if cfg.has("deep_sky"):
		material.set_shader_parameter("deep_sky", load(ContentDB.root + "/" + cfg.deep_sky))
		material.set_shader_parameter("deep_sky_light", float(cfg.deep_sky_light))
	material.set_shader_parameter("world_day", float(cfg.day_light))
	material.set_shader_parameter("world_night", float(cfg.night_light))
	material.set_shader_parameter("world_haze", float(cfg.haze))
	material.set_shader_parameter("world_near_day", float(cfg.get("near_day_light", 1.0)))
	material.set_shader_parameter("world_near_clear", float(cfg.get("near_clear", 0.7)))
	return true


## Where every world is at `gmin`, the farthest first:
## {id, dir, spin, radius} with the spin and the seen radius in radians.
func at(gmin: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _axes.is_empty():  # not in setup: the clock may get its numbers later
		for b: Dictionary in _list:
			_axes[b.id] = _axis(b)
	var turned := SkyDome.star_angle(gmin)
	var pole := SkyDome.pole(_clock.latitude_deg())
	for b: Dictionary in _list:
		if b.has("round"):
			continue
		var dir := direction(b, gmin)
		var before: Array[Dictionary] = []
		for m: Dictionary in _list:
			if m.get("round", "") != b.id:
				continue
			var axis: Vector3 = (_axes[b.id] as Vector3).rotated(pole, turned)
			var place := dir + circling(m, dir, axis, gmin)
			var found := _found(m, place.normalized(), gmin, 1.0 / place.length())
			if place.length() > 1.0:
				out.append(found)
			else:
				before.append(found)
		out.append(_found(b, dir, gmin, 1.0))
		out.append_array(before)
	return out


## Direction to a world that goes round us.
func direction(b: Dictionary, gmin: float) -> Vector3:
	var hours := fmod(gmin, GameClock.GMIN_PER_DAY) / 60.0
	if b.get("moon", false):
		var p := _clock.moon_phase(gmin)
		return SkyLights.direction(
			_clock.moon_elevation_deg(hours, p), _clock.moon_azimuth_deg(hours, p)
		)
	var days := gmin / GameClock.GMIN_PER_DAY
	var behind := float(b.start_deg)
	if b.has("sway_days"):  # goes round the sun beside us: always about as far from it
		behind += float(b.sway_deg) * sin(TAU * days / float(b.sway_days))
	else:
		behind += 360.0 * days / float(b.period_days)
	var swing := float(b.get("swing_deg", 0.0)) * sin(deg_to_rad(behind))
	return _clock.body_direction(hours, behind, float(b.declination_deg) + swing)


## Offset of the world `m` from the one it goes round, which is seen along `dir`
## and turns about `axis`, as a share of the distance to that one.
static func circling(m: Dictionary, dir: Vector3, axis: Vector3, gmin: float) -> Vector3:
	var turn := TAU * gmin / GameClock.GMIN_PER_DAY / float(m.period_days)
	turn += deg_to_rad(float(m.start_deg))
	var side := axis.cross(dir).normalized()
	var deep := side.cross(axis).normalized()
	return tan(deg_to_rad(float(m.distance_deg))) * (side * cos(turn) + deep * sin(turn))


## Hands `material` where the worlds are at `gmin`, and where they were shown
## before, for the shader to go from there.
func show(material: ShaderMaterial, gmin: float) -> void:
	var from: Array[Vector4] = []
	var to: Array[Vector4] = []
	var shape: Array[Vector4] = []
	var axes: Array[Vector4] = []
	var near: PackedFloat32Array = []
	var air: Array[Vector4] = []
	var order: Array[String] = []
	for w in at(gmin):
		var b: Dictionary = w.of
		var now := Vector4(w.dir.x, w.dir.y, w.dir.z, w.spin)
		from.append(_shown.get(b.id, now))
		to.append(now)
		_shown[b.id] = now
		order.append(b.id)
		shape.append(
			Vector4(w.radius, float(b.face), KINDS.get(b.kind, 0.0), float(b.get("light", 1.0)))
		)
		near.append(float(b.get("near", 0.0)))
		var axis: Vector3 = _axes[b.id]
		axes.append(Vector4(axis.x, axis.y, axis.z, float(b.get("rough", 0.0))))
		var c := Color.html(b.get("air", "#000000")).srgb_to_linear()
		air.append(Vector4(c.r, c.g, c.b, float(b.get("rings_to", 0.0))))
	material.set_shader_parameter("prev_worlds", from)
	material.set_shader_parameter("next_worlds", to)
	material.set_shader_parameter("world_shape", shape)
	if order != _order:
		_order = order
		material.set_shader_parameter("world_axis", axes)
		material.set_shader_parameter("world_air", air)
		material.set_shader_parameter("world_near", near)
		material.set_shader_parameter("world_count", order.size())


## The light each planet and the moon throw on the land, the strongest first:
## {id, dir, lux, colour}. What reaches us is the sun's light times how much the
## world sends back, its seen size and its phase (a ball that scatters evenly);
## near the horizon the air takes it. Worlds round other worlds are too small.
func lights(gmin: float, sun_dir: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b: Dictionary in _list:
		if b.has("round") or not b.has("albedo"):
			continue
		var dir := direction(b, gmin)
		var size := sin(deg_to_rad(float(b.radius_deg)))
		var lux := SUN_LUX * float(b.albedo) * size * size * phase(dir, sun_dir)
		lux *= smoothstep(-0.05, 0.25, dir.y)
		if lux > 0.0:
			out.append({"id": b.id, "dir": dir, "lux": lux, "colour": Color.html(b.shine)})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.lux > y.lux)
	return out


## Light of a ball in phase, as a share of when it is full (0..1): `dir` to the
## ball, `sun_dir` to the sun far behind it.
static func phase(dir: Vector3, sun_dir: Vector3) -> float:
	var a := (-dir).angle_to(sun_dir)
	return maxf((sin(a) + (PI - a) * cos(a)) / PI, 0.0)


## Where the world `id` stands at `gmin`.
func direction_of(id: String, gmin: float) -> Vector3:
	for b: Dictionary in _list:
		if b.id == id:
			return direction(b, gmin)
	return Vector3.UP


func _found(b: Dictionary, dir: Vector3, gmin: float, near: float) -> Dictionary:
	var spin := TAU * gmin / 60.0 / float(b.turns_in_h) if b.has("turns_in_h") else 0.0
	return {
		"id": b.id,
		"of": b,
		"dir": dir,
		"spin": spin,
		"radius": deg_to_rad(float(b.radius_deg)) * near,
	}


## The axis a world turns about, in star space: leaning `slant_deg` to the side
## and `lean_deg` toward us as it is seen on the first day.
func _axis(b: Dictionary) -> Vector3:
	var pole := SkyDome.pole(_clock.latitude_deg())
	var dir := Vector3.FORWARD
	if b.has("round"):
		for p: Dictionary in _list:
			if p.id == b.round:
				dir = direction(p, 0.0)
	else:
		dir = direction(b, 0.0)
	var up := (pole - dir * pole.dot(dir)).normalized()
	up = up.rotated(dir, deg_to_rad(float(b.get("slant_deg", 0.0))))
	return up.rotated(up.cross(dir).normalized(), deg_to_rad(float(b.get("lean_deg", 0.0))))
