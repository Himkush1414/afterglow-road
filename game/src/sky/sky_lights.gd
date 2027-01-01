class_name SkyLights
extends Node3D
## The sun and the moon as two directional lights (08 §2.2, §2.3). Their
## directions follow the clock; colour and energy come from the sky ramp
## and the moon's phase. Only one casts shadows: the sun while its
## elevation is above sun_shadow_above_deg, else the moon. They turn every
## frame; the rest is updated once per game minute.
## With planets in the sky ("planetshine" of the worlds tuning) the moon's light
## is that of the world which shines strongest, and a second one without shadows
## that of the next. Where two change places both are equally strong and the
## shadows are gone, so nobody sees them change.

## The strongest world has its full shadows when it is so many times as bright
## as the second.
const CLEAR_LEAD := 1.5
## A planet is wide: what shines mirrors it as a soft patch, not as a hot spot
## like the sun.
const PLANET_GLINT := 0.12

var errors: PackedStringArray = []
var sun: DirectionalLight3D
var moon: DirectionalLight3D
## Light of the second brightest world, without shadows.
var second: DirectionalLight3D
## Planets (null: only the moon), set by the sky.
var worlds: SkyWorlds = null:
	set(value):
		worlds = value
		_applied_gmin = -1
## Night light of the worlds now: {strength, rest, colour, dir} (see `share`).
var night := {}
var ramp := SkyRamp.new()
## Cloud cover 0..1, set by the weather.
var cloud_cover := 0.0:
	set(value):
		cloud_cover = clampf(value, 0.0, 1.0)
		_applied_gmin = -1

var _clock: GameClock
var _cfg := {}
var _moon_colour := Color.WHITE
var _applied_gmin := -1
var _lamps: Array[String] = []


func _init() -> void:
	sun = _light("Sun")
	moon = _light("Moon")
	second = _light("Second")
	second.visible = false


## Takes the clock to follow and the "sky" tuning group. False and `errors`
## when the group is missing or its ramp is invalid.
func setup(clock: GameClock, cfg: Dictionary) -> bool:
	_clock = clock
	_cfg = cfg
	errors.clear()
	if cfg.is_empty():
		errors.append("no sky tuning group")
		return false
	if not ramp.setup(cfg.ramp):
		errors.append_array(ramp.errors)
	var c: Variant = cfg.moon_colour
	if c is String and Color.html_is_valid(c):
		_moon_colour = Color.html(c)
	else:
		errors.append("moon_colour: '%s' is not a #RRGGBB colour" % [c])
	_applied_gmin = -1
	return errors.is_empty()


func _process(_delta: float) -> void:
	if _clock == null or not _clock.is_configured() or not errors.is_empty() or _cfg.is_empty():
		return
	var g := int(_clock.now_gmin)
	if g != _applied_gmin:
		apply(float(g))
	turn(_clock.now_gmin)


## Turns both lights to where they are at `gmin`. Every frame, not once per
## game minute: then all shadows would jump together every other second.
func turn(gmin: float) -> void:
	var hours := fmod(gmin, GameClock.GMIN_PER_DAY) / 60.0
	_aim(sun, _clock.sun_elevation_deg(hours), _clock.sun_azimuth_deg(hours))
	if not _lamps.is_empty():
		_aim_at(moon, worlds.direction_of(_lamps[0], gmin))
		if _lamps.size() > 1:
			_aim_at(second, worlds.direction_of(_lamps[1], gmin))
		return
	var p := _clock.moon_phase(gmin)
	_aim(moon, _clock.moon_elevation_deg(hours, p), _clock.moon_azimuth_deg(hours, p))


## Sets both lights for `gmin` game minutes since day 1, 00:00.
func apply(gmin: float) -> void:
	_applied_gmin = int(gmin)
	_lamps.clear()
	night = {}
	var hours := fmod(gmin, GameClock.GMIN_PER_DAY) / 60.0
	var sun_e := _clock.sun_elevation_deg(hours)
	var r := ramp.at(sun_e)
	sun.light_color = r.sun_colour
	sun.light_energy = float(r.sun_energy) * (1.0 - float(_cfg.overcast_sun_dim) * cloud_cover)
	var sun_shadows := sun_e > float(_cfg.sun_shadow_above_deg)
	sun.shadow_enabled = sun_shadows
	moon.shadow_enabled = not sun_shadows
	if worlds != null and shine().size() > 0:
		_apply_worlds(gmin, direction(sun_e, _clock.sun_azimuth_deg(hours)), sun_e)
		turn(gmin)
		return
	turn(gmin)
	var p := _clock.moon_phase(gmin)
	var moon_e := _clock.moon_elevation_deg(hours, p)
	moon.light_color = _moon_colour
	var lit := (
		float(_cfg.moon_energy_base)
		+ float(_cfg.moon_energy_illum) * GameClock.moon_illumination(p)
	)
	moon.light_energy = (
		lit * (1.0 - float(_cfg.moon_cloud_dim) * cloud_cover) if moon_e > 0.0 else 0.0
	)


## The "planetshine" tuning; empty: the moon alone lights the night.
func shine() -> Dictionary:
	return (_cfg.get("worlds", {}) as Dictionary).get("planetshine", {})


func _apply_worlds(gmin: float, sun_dir: Vector3, sun_e: float) -> void:
	var all := worlds.lights(gmin, sun_dir)
	night = share(all, shine())
	# By day eyes are used to the sun: nobody sees what the planets add.
	var dark := 1.0 - smoothstep(-6.0, 3.0, sun_e)
	var open := dark * (1.0 - float(_cfg.moon_cloud_dim) * cloud_cover)
	for i in mini(all.size(), 2):
		_lamps.append(all[i].id)
	moon.light_energy = float(night.first) * open
	moon.light_color = night.colours[0]
	moon.shadow_opacity = night.shadow
	moon.light_specular = PLANET_GLINT
	second.light_specular = 0.0
	second.light_energy = float(night.second) * open
	second.light_color = night.colours[1]
	moon.visible = moon.light_energy > 0.0 or not sun.shadow_enabled
	second.visible = second.light_energy > 0.01


## How the light of `all` worlds (SkyWorlds.lights) falls: {first, second} the
## energies of the two strongest, `rest` what comes from everywhere, `strength`
## all together, `shadow` how dark the shadows of the first are, and `colours`.
## Eyes get used to the light: a hundred times as much looks four times as bright.
static func share(all: Array[Dictionary], cfg: Dictionary) -> Dictionary:
	var lux := [0.0, 0.0, 0.0]
	var total := 0.0
	var blend := Color.BLACK
	for i in all.size():
		total += all[i].lux
		blend += (all[i].colour as Color).srgb_to_linear() * float(all[i].lux)
		if i < 3:
			lux[i] = all[i].lux
	var own := float(cfg.own_colour)
	var base := Color.html(cfg.colour)
	var colours: Array[Color] = [base, base]
	for i in mini(all.size(), 2):
		colours[i] = base.lerp(_bright(all[i].colour), own)
	if total <= 0.0:
		return {
			"first": 0.0,
			"second": 0.0,
			"rest": 0.0,
			"strength": 0.0,
			"shadow": 0.0,
			"colours": colours,
			"colour": base
		}
	var strength := float(cfg.energy) * pow(total / 1000.0, float(cfg.eye))
	var first: float = strength * (lux[0] - lux[2]) / total
	var next: float = strength * (lux[1] - lux[2]) / total
	return {
		"first": first,
		"second": next,
		"rest": strength - first - next,
		"strength": strength,
		"shadow": smoothstep(1.0, CLEAR_LEAD, lux[0] / maxf(lux[1], 1e-6)),
		"colours": colours,
		"colour": base.lerp(_bright((blend / total).linear_to_srgb()), own),
	}


## `c` as bright as a colour can be.
static func _bright(c: Color) -> Color:
	var most := maxf(maxf(c.r, c.g), maxf(c.b, 1e-4))
	return Color(c.r / most, c.g / most, c.b / most)


## Takes the shadow settings of quality preset `v`; without them (no preset
## applied) nothing changes.
func use_preset(v: Dictionary) -> void:
	if v.has("shadow_cascades") and v.has("shadow_distance_m"):
		var blend: bool = v.get("shadow_blend", false)
		set_shadows(int(v.shadow_cascades), float(v.shadow_distance_m), blend)
	# As wide as the sun is in the sky: shadows are sharp where they start and
	# get softer away from what casts them. 0: equally sharp everywhere.
	sun.light_angular_distance = float(v.get("sun_width_deg", 0.0))


## Gives both lights the preset's sun shadow cascades (1, 2 or 4; 3 counts
## as 2) and shadow distance in metres (23 §3). `blend` hides the lines where
## one cascade hands over to the next, for some extra shading cost.
func set_shadows(cascades: int, distance_m: float, blend := false) -> void:
	for light: DirectionalLight3D in [sun, moon, second]:
		light.directional_shadow_mode = shadow_mode(cascades)
		light.directional_shadow_max_distance = distance_m
		light.directional_shadow_blend_splits = blend


## The directional shadow mode for a cascade count (clamped to 1..4).
static func shadow_mode(cascades: int) -> DirectionalLight3D.ShadowMode:
	return [
		DirectionalLight3D.SHADOW_ORTHOGONAL,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
	][clampi(cascades, 1, 4) - 1]


## Distances (metres) at which the sun's shadow cascades split: each split
## fraction in use times the shadow distance; empty for one cascade.
func cascade_splits_m() -> PackedFloat32Array:
	var fractions: Array[float] = []
	match sun.directional_shadow_mode:
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
			fractions = [sun.directional_shadow_split_1]
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
			fractions = [
				sun.directional_shadow_split_1,
				sun.directional_shadow_split_2,
				sun.directional_shadow_split_3,
			]
	var out := PackedFloat32Array()
	for f in fractions:
		out.append(f * sun.directional_shadow_max_distance)
	return out


## The "sky" tuning group given to `setup`.
func sky_config() -> Dictionary:
	return _cfg


## Unit vector toward a body at `elev_deg` above the horizon and `az_deg`
## from north, clockwise; north is −Z and east is +X.
static func direction(elev_deg: float, az_deg: float) -> Vector3:
	var e := deg_to_rad(elev_deg)
	var a := deg_to_rad(az_deg)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


func _aim(light: DirectionalLight3D, elev_deg: float, az_deg: float) -> void:
	_aim_at(light, direction(elev_deg, az_deg))


func _aim_at(light: DirectionalLight3D, toward: Vector3) -> void:
	var up := Vector3.UP if absf(toward.y) < 0.999 else Vector3.FORWARD
	# A directional light shines along its −Z axis, away from the body.
	light.basis = Basis.looking_at(-toward, up)


func _light(light_name: String) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = light_name
	light.shadow_enabled = false
	add_child(light)
	return light
