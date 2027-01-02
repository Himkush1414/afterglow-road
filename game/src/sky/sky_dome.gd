class_name SkyDome
extends WorldEnvironment
## The sky background (08 §2.2): sky.gdshader on a Sky with incremental
## radiance. Once per game minute it computes the sky values for that minute
## and hands the shader the last two sets (prev_/next_) and the moment of the
## change on the shaders' clock (ShaderClock), so the shader blends them
## over the minute's real length without any per-frame parameter change.

## What is left of the light from all sides deep in a cave, and how wide the eye
## opens there.
const CAVE_AMBIENT := 0.05
const CAVE_EXPOSURE := 1.45
const SHADER := "res://shaders/sky.gdshader"
## The same with clouds one looks into (not on the mobile renderer).
const DEEP_SHADER := "res://shaders/sky_deep.gdshader"
## Supported radiance sizes, in Sky.RadianceSize order.
const RADIANCE_SIZES: Array[int] = [32, 64, 128, 256, 512, 1024, 2048]
## Sun elevations (degrees) where the stars start and finish fading in.
const STARS_FROM_DEG := -6.0
const STARS_FULL_DEG := -12.0
## The shaders' clock is measured again this often (game minutes), and
## after any frame longer than HITCH_S (a hitch moves TIME against the wall
## clock; between hitches the offset holds to a few milliseconds).
const MEASURE_EVERY_GMIN := 60
const HITCH_S := 0.2
## Share of the zenith in the sky just over far hills.
const HAZE_SKY := 0.3
## The dawn mist thins out over this height above mist_top_y (metres).
const MIST_EDGE_M := 60.0
## How much of its colour and of its light the sky loses under the darkest
## clouds.
const OVERCAST_GREY := 0.85
const OVERCAST_DIM := 0.2
## Seeing no farther than this (metres) is thick fog; from the second on none.
const FOG_BRIGHT := 0.8
const FOG_FULL_M := 250.0
const FOG_NONE_M := 1200.0
## Values blended by the shader, without their prev_/next_ prefix.
## Sky brightness (linear) at which bounced light starts to have its own
## colour, and from which it has all of it.
const BOUNCE_DUSK := 0.03
const BOUNCE_DAY := 0.2
## Sun elevations between which colours fade to those of the night.
const COLOUR_FULL_DEG := -2.0
const COLOUR_NONE_DEG := -11.0
## Strength of the planets' light, in "energy" of the planetshine tuning, at
## which the night sky is as bright as it gets.
const FULL_SHINE := 1.7
const KEYS: Array[String] = [
	"zenith",
	"horizon",
	"horizon_sun",
	"sun_colour",
	"sun_dir",
	"moon_dir",
	"stars",
	"star_angle",
	"cloud_cover",
	"cloud_darkness",
	"cloud_kind",
	"glow",
]
## The glow band's azimuth and end are handed to the shader again only
## when they move by more than this (degrees).
const GLOW_STEP_DEG := 0.25
## Share of the fair weather clouds left once the sun is this far down.
const NIGHT_CLOUD_SHARE := 0.0
const NIGHT_CLOUDS_DEG := -9.0
## The film curves a "tonemap" may name. AgX greys strong colours and is calm;
## "filmic" keeps them pure, for a rich picture.
const TONE_CURVES := {"agx": Environment.TONE_MAPPER_AGX, "filmic": Environment.TONE_MAPPER_FILMIC}
## The view turns from the first to the second speed (degrees a second); the
## stars follow within this time (s), as the smoothing of the picture does.
const TURN_MIN := 1.0
const TURN_FULL := 14.0
const TURN_S := 0.09
## Pale leaves lose their glow while the sun sinks between these heights:
## the light of the dusk makes them white against the dark ground.
const LEAVES_BRIGHT_DEG := 1.0
const LEAVES_DARK_DEG := -6.0
## Cloud noise textures: side in pixels and FastNoiseLite settings
## (frequency per pixel, octaves, seed).
const NOISE_SIDE := 512
const CUMULUS_NOISE := [0.0125, 5, 11]
const CIRRUS_NOISE := [0.006, 4, 23]
const PUFF_NOISE := [0.07, 3, 37]
const PUFF_SIDE := 64
## Metres per repeat of the cumulus noise, in the sky and in its shadow.
const CUMULUS_TILE_M := 8200.0

var errors: PackedStringArray = []
var material: ShaderMaterial
var sky: Sky
## Set by the weather: cloud cover 0..1 (also dims the stars), darkness of
## the cloud undersides 0..1, and the wind in m/s on the map plane (x east,
## y south) that the clouds drift with.
var cloud_cover := 0.0
var cloud_darkness := 0.0
## How tall the heaps grow, thin ice cloud, small cells high up, rainbow: 0 .. 1.
var cloud_kind := Vector4(1.0, 0.5, 0.0, 0.0)
var wind := Vector2.ZERO
## Set by the weather: visibility in metres (0 = no fog) and whether the
## dawn mist may form (clear weather).
var visibility_m := 0.0
var mist_allowed := true
## Height of the viewer (the current camera), for the mist.
var viewer_y := 0.0
## Volumetric fog on (desktop presets that ask for it, Forward+ only).
var volumetric := false
## The glow band (08 §2.6): the point it leads to (engine coordinates),
## whether one is known, and whether the story has ended (the band then
## stops at the target and brightens).
var glow_target := Vector3.ZERO
var has_glow_target := false
var story_ended := false
## Tiling noise of the two cloud layers.
var cumulus_texture: NoiseTexture2D
var cirrus_texture: NoiseTexture2D
## The birds around the viewer (null: content without them).
var birds: Birds = null
## Gets used to shade and light ("adapt" of the environment tuning).
var eye_light := EyeLight.new()
## The hollow places under the land, or null, and how deep 0..1 the viewer is in
## one: there the day goes out.
var caves: Caves
var under := 0.0
## The air of the land the viewer is in ("place_haze" of the environment tuning).
var place_haze := PlaceHaze.new()
## The colours of the stretch of land the viewer is in ("area_looks" tuning).
var area_looks := AreaLooks.new()
## Mist banks and low clouds (null: content without them).
var mist: MistBanks = null
## Low clouds on far mountains (the "far" part of the "mist" tuning).
var far_clouds: MistBanks = null
## Planets and moons (null: content without them).
var worlds: SkyWorlds = null
## Parameter updates so far (one per game minute shown).
var updates := 0

var _clock: GameClock
var _lights: SkyLights
var _ramp: SkyRamp
var _next := {}
var _air := AreaLooks.PLAIN
var _shown_gmin := -1
## Where the viewer is, for the look of the land there.
var _eye := Vector3.ZERO
## Cloud drift (metres) at the shaders' time _drift_t0, continued since
## with _drift_wind.
var _drift := Vector2.ZERO
var _drift_t0 := -1.0
var _drift_wind := Vector2.ZERO
## Light of a full, large world on the clouds at night (linear).
var _cloud_lamp := Color.BLACK
var _night_share := NIGHT_CLOUD_SHARE
## Light of the planets in the shown minute (SkyLights.share and its `dir`).
var _shine := {}
var _env := {}
var _glow := {}
## Where the view looked in the last frame, how fast it turns (0..1), and what
## the shader knows of it.
var _looked := Vector3.ZERO
var _turn := 0.0
var _turn_shown := 0.0
## Strength of the sun rays now, and the density of the fog without them.
var _rays := 0.0
var _fog_density := 0.0
var _ambient := 1.0
var _glow_azimuth := -1000.0
var _glow_end := -1000.0


## Builds the sky for `clock`, coloured by the ramp of `lights`, with a
## radiance map of `radiance_size` pixels, and sets the environment from the
## "environment" tuning group `env_cfg` (tone mapping, glow, ambient floor)
## when given. False and `errors` when the size is not supported, the ramp
## is empty or a colour does not parse.
func setup(
	clock: GameClock, lights: SkyLights, radiance_size: int, env_cfg: Dictionary = {}
) -> bool:
	errors.clear()
	_clock = clock
	_lights = lights
	_ramp = lights.ramp
	if _ramp.rows.is_empty():
		errors.append("sky ramp is empty")
	var size_index := RADIANCE_SIZES.find(radiance_size)
	if size_index < 0:
		errors.append("radiance size %d is not one of %s" % [radiance_size, RADIANCE_SIZES])
		size_index = RADIANCE_SIZES.find(128)
	material = ShaderMaterial.new()
	var deep := Water.uses_desktop_path()
	material.shader = load(shader_path())
	sky = Sky.new()
	sky.sky_material = material
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = size_index as Sky.RadianceSize
	if environment == null:
		environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var rollover: float = ProjectSettings.get_setting(
		"rendering/limits/time/time_rollover_secs", 3600.0
	)
	material.set_shader_parameter("time_rollover_s", rollover)
	cumulus_texture = noise_texture(CUMULUS_NOISE)
	cirrus_texture = noise_texture(CIRRUS_NOISE)
	material.set_shader_parameter("cumulus_tex", cumulus_texture)
	material.set_shader_parameter("cirrus_tex", cirrus_texture)
	material.set_shader_parameter("cumulus_tile_m", CUMULUS_TILE_M)
	if deep:
		material.set_shader_parameter("puff_tex", puff_texture(PUFF_NOISE))
		_setup_clouds(lights.sky_config().get("clouds", {}))
	RenderingServer.global_shader_parameter_set("cloud_shadow_tex", cumulus_texture)
	RenderingServer.global_shader_parameter_set("cloud_shadow_tile_m", CUMULUS_TILE_M)
	RenderingServer.global_shader_parameter_set("cloud_time_rollover_s", rollover)
	_drift = Vector2.ZERO
	_drift_t0 = -1.0
	_setup_glow(lights.sky_config().get("glow", {}))
	worlds = SkyWorlds.new()
	if not worlds.setup(clock, lights.sky_config().get("worlds", {}), material):
		errors.append_array(worlds.errors)
		worlds = null
	lights.worlds = worlds
	if not env_cfg.is_empty():
		_setup_environment(env_cfg)
	_setup_birds(ContentDB.tuning("birds"))
	_next.clear()
	_shown_gmin = -1
	_measure_time.call_deferred()
	return errors.is_empty()


func _process(delta: float) -> void:
	if _clock == null or not _clock.is_configured() or material == null:
		return
	if delta > HITCH_S:
		_measure_time.call_deferred()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		_eye = cam.global_position
		viewer_y = _eye.y
	var g := int(_clock.now_gmin)
	if g != _shown_gmin:
		show_minute(g)
	if cam != null:
		follow_glow(cam.global_position)
		_go_under(cam.global_position)
		_adapt(delta, cam.global_position)
		_follow_turn(delta, -cam.global_basis.z)
		if birds != null:
			var sun: Vector3 = _next.sun_dir
			birds.fly(delta, cam.global_position, sun.y, visibility_m)
		if mist != null:
			mist.follow(cam.global_position)
		if far_clouds != null:
			far_clouds.follow(cam.global_position)


## The land whose shade and haze the picture follows.
func know_land(world: WorldData) -> void:
	area_looks = AreaLooks.of(ContentDB.tuning("area_looks").get("looks", []), world)
	area_looks.push(world.size_m)
	eye_light.cover_at = world.tree_cover_at
	place_haze.cover_at = world.tree_cover_at
	place_haze.biome_at = world.biome_at
	place_haze.ground_at = world.height_at


## Tells the stars how fast the view turns (see view_turn in the shader).
func _follow_turn(delta: float, looks: Vector3) -> void:
	if delta <= 0.0:
		return
	var speed := rad_to_deg(_looked.angle_to(looks)) / delta if _looked != Vector3.ZERO else 0.0
	_looked = looks
	var turn := lerpf(_turn, smoothstep(TURN_MIN, TURN_FULL, speed), 1.0 - exp(-delta / TURN_S))
	if absf(turn - _turn_shown) > 0.01 or (turn < 0.001 and _turn_shown > 0.0):
		_turn_shown = 0.0 if turn < 0.001 else turn
		material.set_shader_parameter("view_turn", _turn_shown)
	_turn = turn


## The day fails for a viewer who goes into a cave.
func _go_under(eye: Vector3) -> void:
	if caves == null or environment == null:
		return
	var now := caves.deep(eye)
	if is_equal_approx(now, under):
		return
	under = now
	_dim()


func _dim() -> void:
	environment.ambient_light_energy = _ambient * lerpf(1.0, CAVE_AMBIENT, under)
	environment.fog_light_energy = 1.0 - under
	_lights.visible = under < 1.0


func _adapt(delta: float, eye: Vector3) -> void:
	if environment == null or eye_light.cfg.is_empty():
		return
	var sun: Vector3 = _next.sun_dir
	var factor := eye_light.factor(delta, eye, smoothstep(0.03, 0.25, sun.y))
	if place_haze.follow(delta, eye):
		_apply_fog(_next, _hours(_shown_gmin))
	if environment.volumetric_fog_enabled and _rays > 0.0:
		_rays_in_wood()
	environment.tonemap_exposure = (
		float(_env.exposure)
		* factor
		* place_haze.light()
		* lerpf(float(_air.exposure), CAVE_EXPOSURE, under)
	)


func _setup_birds(cfg: Dictionary) -> void:
	if birds != null:
		birds.free()
		birds = null
	if cfg.is_empty():
		return
	birds = Birds.new()
	birds.name = "Birds"
	birds.top_level = true
	add_child(birds)
	if not birds.setup(cfg, Rng.save_seed):
		errors.append_array(birds.errors)


## Adds mist banks over the terrain (see MistBanks.setup) from the "mist"
## tuning `cfg`; none when it is empty.
func add_mist(cfg: Dictionary, height_at: Callable, depth_at: Callable, amount: float) -> void:
	if cfg.is_empty():
		return
	mist = _banks("MistBanks", cfg, height_at, depth_at, amount)
	if cfg.has("far") and Water.uses_desktop_path():
		var far := cfg.duplicate()
		far.merge(cfg.far, true)
		far_clouds = _banks("FarClouds", far, height_at, depth_at, amount)


func _banks(
	id: String, cfg: Dictionary, height_at: Callable, depth_at: Callable, amount: float
) -> MistBanks:
	var b := MistBanks.new()
	b.name = id
	b.top_level = true
	add_child(b)
	if b.setup(cfg, height_at, depth_at, amount, Water.uses_desktop_path()):
		return b
	errors.append_array(b.errors)
	b.free()
	return null


## Hands the shader the values of game minute `gmin`, blending from the
## values shown before.
func show_minute(gmin: int) -> void:
	_shown_gmin = gmin
	_air = area_looks.air_at(_eye)
	_shine = shine_at(float(gmin))
	var now := values_at(float(gmin))
	_show_sun(float(gmin), now)
	material.set_shader_parameter("pole", pole(_clock.latitude_deg()))
	for key in KEYS:
		material.set_shader_parameter("prev_" + key, _next.get(key, now[key]))
		material.set_shader_parameter("next_" + key, now[key])
	_next = now
	if worlds != null:
		worlds.show(material, float(gmin))
		if not _cloud_lamp.is_equal_approx(Color.BLACK):
			var c: Color = _cloud_lamp * float(_shine.get("strength", 0.0))
			c *= (_shine.get("colour", Color.WHITE) as Color).srgb_to_linear()
			var from: Vector3 = _shine.get("dir", Vector3.UP)
			material.set_shader_parameter("night_lamp_dir", from)
			material.set_shader_parameter("night_lamp", Vector3(c.r, c.g, c.b))
	var scale := maxf(_clock.time_scale, 1e-3)
	var t0 := ShaderClock.now()
	_advance_drift(t0)
	material.set_shader_parameter("cloud_offset", _drift)
	material.set_shader_parameter("cloud_wind", wind)
	RenderingServer.global_shader_parameter_set("cloud_shadow_drift", _drift)
	RenderingServer.global_shader_parameter_set("cloud_shadow_wind", wind)
	RenderingServer.global_shader_parameter_set("cloud_shadow_t0", t0)
	RenderingServer.global_shader_parameter_set("cloud_shadow_cover", now.cloud_cover)
	RenderingServer.global_shader_parameter_set(
		"plant_night", night_at(_clock.sun_elevation_deg(_hours(gmin)))
	)
	var most := look_most(
		_env.get("night_looks", []), night_at(_clock.sun_elevation_deg(_hours(gmin)))
	)
	RenderingServer.global_shader_parameter_set("area_look_most", most)
	material.set_shader_parameter("blend_s", _clock.gmin_real_s() / scale)
	material.set_shader_parameter("blend_t0", t0)
	_ambient = float(now.ambient_energy)
	environment.ambient_light_energy = _ambient * lerpf(1.0, CAVE_AMBIENT, under)
	if _env.has("bounce"):
		var bounce := bounce_colour(_env.bounce, now.zenith, now.horizon)
		environment.ambient_light_color = bounce
		var in_cave := bounce.srgb_to_linear() * _ambient
		RenderingServer.global_shader_parameter_set(
			"cave_day", Vector4(in_cave.r, in_cave.g, in_cave.b, 1.0)
		)
	if _env.has("saturation"):
		environment.adjustment_saturation = saturation_at(
			_env, _clock.sun_elevation_deg(_hours(gmin))
		)
	_apply_fog(now, _hours(gmin))
	if mist != null:
		mist.light(_hours(gmin), cloud_cover, mist_allowed, now)
	if far_clouds != null:
		far_clouds.light(_hours(gmin), cloud_cover, false, now)
		# Nobody sees them through thick fog.
		far_clouds.visible = far_clouds.visible and thick_fog(visibility_m) < 0.5
	updates += 1
	if gmin % MEASURE_EVERY_GMIN == 0:
		_measure_time.call_deferred()


## The values the sky shows now.
func shown_values() -> Dictionary:
	return _next


## Fair weather clouds melt away after sunset; those of bad weather
## (`darkness`) stay. `sun_deg`: height of the sun.
## `share` of them stays where the night has light for them.
static func night_cover(
	cover: float, darkness: float, sun_deg: float, share := NIGHT_CLOUD_SHARE
) -> float:
	var night := 1.0 - smoothstep(NIGHT_CLOUDS_DEG, 0.0, sun_deg)
	var fair := 1.0 - smoothstep(0.25, 0.6, darkness)
	return cover * (1.0 - (1.0 - share) * night * fair)


## The light of the planets at `gmin` and where the strongest stands; empty
## without planets that shine.
func shine_at(gmin: float) -> Dictionary:
	if worlds == null or _lights.shine().is_empty():
		return {}
	var hours := _hours(gmin)
	var e := _clock.sun_elevation_deg(hours)
	var all := worlds.lights(gmin, SkyLights.direction(e, _clock.sun_azimuth_deg(hours)))
	var out := SkyLights.share(all, _lights.shine())
	out["dir"] = all[0].dir if not all.is_empty() else Vector3.UP
	return out


## The colour `c` of a night sky in which the planets `shine`: the air takes
## some of their colour, and is brighter the more light they send. `dark`: 0 by
## day .. 1 at night.
static func planet_lit(c: Color, shine: Dictionary, cfg: Dictionary, dark: float) -> Color:
	if shine.is_empty() or dark <= 0.0:
		return c
	var k := sent(shine, cfg)
	var gain := lerpf(float(cfg.sky_least), float(cfg.sky_most), k)
	var tint := Color.WHITE.lerp(shine.colour, float(cfg.sky_tint) * k)
	return c.lerp(Color(c.r * tint.r * gain, c.g * tint.g * gain, c.b * tint.b * gain, c.a), dark)


## How much light the planets send, 0..1.
static func sent(shine: Dictionary, cfg: Dictionary) -> float:
	return clampf(float(shine.strength) / float(cfg.energy) / FULL_SHINE, 0.0, 1.0)


## The sun's disc: its path is an oval, so it grows and shrinks over the year.
## Plants learn where it stands, for the light that comes through their leaves.
func _show_sun(gmin: float, now: Dictionary) -> void:
	var cfg: Dictionary = _lights.sky_config().get("sun", {})
	if not cfg.is_empty():
		material.set_shader_parameter("sun_radius_deg", sun_radius(gmin, cfg))
	# By day the sun, at night the brightest planet.
	var lamp := _lights.sun
	var d: Vector3 = now.sun_dir
	if d.y < -0.03 and not _shine.is_empty():
		lamp = _lights.moon
		d = _shine.dir
	var open := smoothstep(0.0, 0.12, d.y) * (1.0 - cloud_cover)
	RenderingServer.global_shader_parameter_set("plant_sun", Vector4(d.x, d.y, d.z, open))
	var c := lamp.light_color.srgb_to_linear() * lamp.light_energy
	RenderingServer.global_shader_parameter_set("plant_sun_light", Vector3(c.r, c.g, c.b))


## Seen radius of the sun in degrees at `gmin`.
static func sun_radius(gmin: float, cfg: Dictionary) -> float:
	var year := gmin / GameClock.GMIN_PER_DAY / float(cfg.year_days)
	return float(cfg.radius_deg) * (1.0 + float(cfg.swing) * cos(TAU * year))


## Sky values at `gmin` game minutes since day 1, 00:00.
func values_at(gmin: float) -> Dictionary:
	var hours := fmod(gmin, GameClock.GMIN_PER_DAY) / 60.0
	var e := _clock.sun_elevation_deg(hours)
	var r := _ramp.at(e)
	var p := _clock.moon_phase(gmin)
	var fade := clampf((STARS_FROM_DEG - e) / (STARS_FROM_DEG - STARS_FULL_DEG), 0.0, 1.0)
	var cover := night_cover(cloud_cover, cloud_darkness, e, _night_share)
	var dark := 1.0 - smoothstep(-10.0, -2.0, e)
	var shine := shine_at(gmin)
	var lit := planet_lit.bind(shine, _lights.shine(), dark)
	var ground := 1.0
	if not shine.is_empty():
		ground = lerpf(1.0, float(_lights.shine().ground), dark * sent(shine, _lights.shine()))
	return {
		"zenith": overcast(lit.call(_aired(r.zenith, "zenith")), cloud_darkness),
		"horizon": overcast(lit.call(_aired(r.horizon, "horizon")), cloud_darkness),
		"horizon_sun": overcast(r.horizon_sun, cloud_darkness),
		"sun_colour": r.sun_colour,
		"sun_dir": SkyLights.direction(e, _clock.sun_azimuth_deg(hours)),
		"moon_dir":
		SkyLights.direction(_clock.moon_elevation_deg(hours, p), _clock.moon_azimuth_deg(hours, p)),
		"stars": fade * (1.0 - cover),
		"star_angle": star_angle(gmin),
		"cloud_cover": cover,
		"cloud_darkness": cloud_darkness,
		"cloud_kind": cloud_kind,
		"glow": glow_strength(e),
		"ambient_energy": float(r.ambient_energy) * ground,
	}


## The sky colour `c` as the land the viewer is in has it.
func _aired(c: Color, key: String) -> Color:
	if not _air.has(key):
		return c
	return AreaLooks.tinted(c, _air[key], float(_air.tint), float(_air.gain))


## The sky shader for the renderer and preset in use.
static func shader_path() -> String:
	return DEEP_SHADER if Water.uses_desktop_path() else SHADER


## Sky colour `c` under clouds as dark as `darkness` (0..1): greyer and dimmer.
static func overcast(c: Color, darkness: float) -> Color:
	var grey := c.srgb_to_linear().get_luminance()
	var tone := Color(grey, grey, grey).linear_to_srgb()
	return c.lerp(tone, OVERCAST_GREY * darkness).darkened(OVERCAST_DIM * darkness)


## Light thrown back by leaves and ground: the `colour` of the "bounce"
## numbers `cfg`, `gain` times as bright as the middle of the sky colours.
## As the sky darkens it turns to the sky's own colour, as the eye sees it.
static func bounce_colour(cfg: Dictionary, zenith: Color, horizon: Color) -> Color:
	var tint := Color.html(cfg.colour).srgb_to_linear()
	var sky := zenith.srgb_to_linear().lerp(horizon.srgb_to_linear(), 0.5)
	var bright := sky.get_luminance()
	var k := bright / maxf(tint.get_luminance(), 1e-4)
	var day := smoothstep(BOUNCE_DUSK, BOUNCE_DAY, bright)
	var c := sky.lerp(Color(tint.r * k, tint.g * k, tint.b * k), day)
	return (c * float(cfg.gain)).linear_to_srgb()


## Colour strength at sun elevation `sun_deg`: eyes see little colour in the
## dark, so it falls to night_saturation while the sun sets.
static func saturation_at(cfg: Dictionary, sun_deg: float) -> float:
	var full := float(cfg.saturation)
	var night := float(cfg.get("night_saturation", full))
	return lerpf(night, full, smoothstep(COLOUR_NONE_DEG, COLOUR_FULL_DEG, sun_deg))


## How dark pale leaves are: 0 by day, 1 at night.
static func night_at(sun_deg: float) -> float:
	return 1.0 - smoothstep(LEAVES_DARK_DEG, LEAVES_BRIGHT_DEG, sun_deg)


## The most light and colour of greens, and of the rest, the land has (see
## area_look.gdshaderinc): no limit by day, `night` of the tuning in the dark.
static func look_most(night: Array, dark: float) -> Vector4:
	if night.size() != 4 or dark <= 0.0:
		return Vector4(2.0, 2.0, 2.0, 2.0)
	var full := Vector4(night[0], night[1], night[2], night[3])
	return Vector4(1.1, 1.1, 1.1, 1.1).lerp(full, dark)


## Glow band strength at sun elevation `sun_deg`: 0 with the sun up, full
## at full_below_deg, dimmed by cloud cover, times ended_gain after the end.
func glow_strength(sun_deg: float) -> float:
	if _glow.is_empty():
		return 0.0
	var k := clampf(sun_deg / float(_glow.full_below_deg), 0.0, 1.0)
	k *= 1.0 - float(_glow.cloud_dim) * cloud_cover
	return k * (float(_glow.ended_gain) if story_ended else 1.0)


## Compass azimuth (degrees) of the band's bright end seen from `viewer`
## (engine coordinates): the bearing to the target, clamped to the tuning's
## range; the middle of the range without a target.
func glow_azimuth_deg(viewer: Vector3) -> float:
	var lo := float(_glow.get("azimuth_min_deg", 0.0))
	var hi := float(_glow.get("azimuth_max_deg", 0.0))
	if not has_glow_target:
		return (lo + hi) * 0.5
	var to := glow_target - viewer
	var bearing := rad_to_deg(atan2(to.x, -to.z))
	var mid := (lo + hi) * 0.5
	return clampf(mid + wrapf(bearing - mid, -180.0, 180.0), lo, hi)


## Hands the shader the band's azimuth and end for `viewer` when they moved
## by more than GLOW_STEP_DEG.
func follow_glow(viewer: Vector3) -> void:
	if _glow.is_empty() or material == null:
		return
	var az := glow_azimuth_deg(viewer)
	if absf(az - _glow_azimuth) > GLOW_STEP_DEG:
		_glow_azimuth = az
		material.set_shader_parameter("glow_azimuth", deg_to_rad(az))
	var end := 0.0
	if story_ended and has_glow_target:
		var to := glow_target - viewer
		end = rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length()))
	if absf(end - _glow_end) > GLOW_STEP_DEG:
		_glow_end = end
		material.set_shader_parameter("glow_end_elev", deg_to_rad(maxf(end, 0.0)))


## Finds the band's target place in the world's pois.json.
func find_glow_target(world: WorldData) -> void:
	has_glow_target = false
	if _glow.is_empty() or not world.hashes.has("pois.json"):
		return
	var doc: Variant = JSON.parse_string(world.read_text("pois.json"))
	if not doc is Dictionary:
		return
	for p: Dictionary in doc.get("pois", []):
		if p.id == _glow.target_poi:
			glow_target = world.map_to_world(Vector3(float(p.x), float(p.y), float(p.z)))
			has_glow_target = true


func _hours(gmin: float) -> float:
	return fmod(gmin, GameClock.GMIN_PER_DAY) / 60.0


## Exponential fog density for a visibility in metres (08 §4.4): `k` over
## the visibility, so `k` is the optical depth at that distance.
static func fog_density(visibility: float, k: float) -> float:
	return k / visibility if visibility > 0.0 else 0.0


## Colour of the haze before far hills: that of the sky just over them, or
## they would stand out paler than the sky at a low sun.
static func haze_colour(horizon: Color, zenith: Color) -> Color:
	return horizon.lerp(zenith, HAZE_SKY)


## How thick the fog is, 0 .. 1: none when one sees FOG_NONE_M far.
static func thick_fog(visibility: float) -> float:
	if visibility <= 0.0:
		return 0.0
	return 1.0 - smoothstep(FOG_FULL_M, FOG_NONE_M, visibility)


## The colour `c` of far air under clouds as dark as `darkness`: the cool grey
## of the clouds, as bright as before.
static func rain_grey(c: Color, darkness: float) -> Color:
	var bright := c.srgb_to_linear().get_luminance()
	var grey := Color(bright * 0.90, bright * 1.0, bright * 1.14).linear_to_srgb()
	return c.lerp(grey, clampf(darkness * 1.25, 0.0, 0.92))


## How much the fog covers the sky: 0 at clear_m and beyond, 1 at full_m
## and nearer, falling with the logarithm of the visibility between.
static func sky_affect(visibility: float, clear_m: float, full_m: float) -> float:
	if visibility <= 0.0:
		return 0.0
	var k := 1.0 - log(maxf(visibility, full_m) / full_m) / log(clear_m / full_m)
	return clampf(k, 0.0, 1.0) ** 2


## Strength of the sun rays, 0..1: full while the sun is up and below
## full_below_deg, none above none_above_deg or under the horizon, dimmed by
## the cloud cover.
static func rays_strength(sun_deg: float, cover: float, cfg: Dictionary) -> float:
	var high := smoothstep(float(cfg.full_below_deg), float(cfg.none_above_deg), sun_deg)
	var up := smoothstep(-2.0, 2.0, sun_deg)
	return up * (1.0 - high) * (1.0 - float(cfg.cloud_dim) * cover)


## Dawn mist strength at clock `hours`: 1 between from_h and to_h, fading
## in and out over fade_h at both ends.
static func mist_factor(hours: float, from_h: float, to_h: float, fade_h: float) -> float:
	if hours < from_h - fade_h or hours > to_h + fade_h:
		return 0.0
	var f := 1.0
	if fade_h > 0.0:
		f = minf(clampf((hours - (from_h - fade_h)) / fade_h, 0.0, 1.0), f)
		f = minf(clampf((to_h + fade_h - hours) / fade_h, 0.0, 1.0), f)
	return f


## Depth fog from the visibility in the horizon colour, the sky covered by
## it as far as sky_affect says, and volumetric fog of the same density when
## on. The dawn mist makes the fog mist_mult times as dense while the viewer
## is below mist_top_y (thinning out over MIST_EDGE_M above it). Not as height
## fog: that greys what is near as much as what is far.
func _apply_fog(now: Dictionary, hours: float) -> void:
	if _env.is_empty():
		return
	var density := fog_density(visibility_m * float(_air.visibility), float(_env.fog_k))
	var mist := 0.0
	if mist_allowed:
		mist = mist_factor(
			hours, float(_env.mist_from_h), float(_env.mist_to_h), float(_env.mist_fade_h)
		)
	density += place_haze.density(float(_env.fog_k))
	environment.fog_enabled = density > 0.0
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	var top := float(_env.mist_top_y)
	mist *= 1.0 - smoothstep(top, top + MIST_EDGE_M, viewer_y)
	environment.fog_density = density * lerpf(1.0, float(_env.mist_mult), mist)
	var air := haze_colour(now.horizon, now.zenith)
	if _air.has("haze"):
		air = AreaLooks.tinted(air, _air.haze, float(_air.haze_tint), float(_air.haze_gain))
	var thick := thick_fog(visibility_m)
	air = rain_grey(air, maxf(cloud_darkness, thick))
	# Light wanders about in fog: by day it is brighter than far hills.
	if thick > 0.0:
		var day := smoothstep(0.0, 0.4, (now.sun_dir as Vector3).y)
		air = (air.srgb_to_linear() * (1.0 + FOG_BRIGHT * thick * day)).linear_to_srgb()
	environment.fog_light_color = place_haze.colour(air)
	environment.fog_light_energy = 1.0 - under
	environment.fog_aerial_perspective = 0.0
	environment.fog_sky_affect = sky_affect(
		visibility_m, float(_env.sky_fog_clear_m), float(_env.sky_fog_full_m)
	)
	environment.volumetric_fog_enabled = volumetric and density > 0.0
	environment.volumetric_fog_density = density
	environment.volumetric_fog_albedo = now.horizon
	_apply_rays(now.sun_dir)


## Sun rays: toward a low sun the depth fog takes the sun's colour, and the
## volumetric fog, when on, gets dense enough that the light falling between
## the trees shows as shafts.
func _apply_rays(sun_dir: Vector3) -> void:
	var cfg: Dictionary = _env.get("rays", {})
	var k := 0.0
	if not cfg.is_empty():
		k = rays_strength(rad_to_deg(asin(clampf(sun_dir.y, -1.0, 1.0))), cloud_cover, cfg)
	environment.fog_sun_scatter = k * float(cfg.get("scatter", 0.0))
	if not environment.volumetric_fog_enabled or cfg.is_empty():
		return
	_rays = k
	_fog_density = environment.volumetric_fog_density
	environment.volumetric_fog_albedo = environment.volumetric_fog_albedo.lerp(
		Color.html(cfg.colour), k
	)
	environment.volumetric_fog_anisotropy = float(cfg.anisotropy)
	environment.volumetric_fog_length = float(cfg.length_m)
	environment.volumetric_fog_ambient_inject = k * float(cfg.sky_energy)
	environment.volumetric_fog_sky_affect = float(cfg.get("sky_affect", 1.0))
	_rays_in_wood()


## Under trees the rays are "wood" times as strong: between trunks one sees them
## as shafts, on open land they would only wash out the view.
func _rays_in_wood() -> void:
	var cfg: Dictionary = _env.get("rays", {})
	var wood := lerpf(1.0, float(cfg.get("wood", 1.0)), eye_light.used_to)
	environment.volumetric_fog_density = _fog_density + _rays * float(cfg.density) * wood
	_lights.sun.light_volumetric_fog_energy = lerpf(1.0, float(cfg.sun_energy) * wood, _rays)


## Tone mapping AgX, exposure and white, glow, and the ambient floor
## (08 §2.2, §2.4).
func _setup_environment(cfg: Dictionary) -> void:
	_env = cfg
	var cells: Array = (cfg.get("rays", {}) as Dictionary).get("cells", [])
	if cells.size() == 2:
		# across the view and into its depth: finer cells make narrower shafts
		RenderingServer.environment_set_volumetric_fog_volume_size(int(cells[0]), int(cells[1]))
	environment.tonemap_mode = TONE_CURVES[cfg.get("tonemap", "agx")]
	environment.tonemap_exposure = float(cfg.exposure)
	eye_light.cfg = cfg.get("adapt", {})
	place_haze.cfg = cfg.get("place_haze", {})
	environment.tonemap_white = float(cfg.tonemap_white)
	# what the curve takes from strong colours is given back here
	environment.adjustment_enabled = cfg.has("saturation")
	environment.adjustment_saturation = float(cfg.get("saturation", 1.0))
	environment.adjustment_contrast = float(cfg.get("contrast", 1.0))
	environment.glow_enabled = true
	environment.glow_intensity = float(cfg.glow_intensity)
	environment.glow_hdr_threshold = float(cfg.glow_threshold)
	if cfg.has("bounce"):
		environment.ambient_light_sky_contribution = 1.0 - float(cfg.bounce.share)
	var c: Variant = cfg.ambient_floor_colour
	if c is String and Color.html_is_valid(c):
		var lin := Color.html(c).srgb_to_linear() * float(cfg.ambient_floor_energy)
		material.set_shader_parameter("ambient_floor", Vector3(lin.r, lin.g, lin.b))
	else:
		errors.append("ambient_floor_colour: '%s' is not a #RRGGBB colour" % [c])


## The cube of cloud and the numbers of the cumulus ("clouds" of the tuning).
func _setup_clouds(cfg: Dictionary) -> void:
	if cfg.is_empty():
		return
	var tex: Texture3D = load(ContentDB.root + "/" + cfg.volume)
	if tex == null:
		errors.append("clouds: no volume '%s'" % cfg.volume)
		return
	material.set_shader_parameter("cloud_volume", tex)
	material.set_shader_parameter("cloud_volume_m", float(cfg.volume_m))
	material.set_shader_parameter("cumulus_thick_m", float(cfg.thick_m))
	material.set_shader_parameter("cloud_steps", int(cfg.steps))
	material.set_shader_parameter("cloud_loss", float(cfg.loss))
	_cloud_lamp = Color.html(cfg.night_colour).srgb_to_linear() * float(cfg.night_light)
	_night_share = float(cfg.night_share)


func _setup_glow(cfg: Dictionary) -> void:
	_glow = cfg
	_glow_azimuth = -1000.0
	_glow_end = -1000.0
	if cfg.is_empty():
		return
	for key: String in ["centre_colour", "edge_colour"]:
		var c: Variant = cfg[key]
		if c is String and Color.html_is_valid(c):
			material.set_shader_parameter("glow_" + key.trim_suffix("_colour"), Color.html(c))
		else:
			errors.append("glow.%s: '%s' is not a #RRGGBB colour" % [key, c])
	# 08 §2.6 gives the width as the full width at half maximum.
	material.set_shader_parameter("glow_sigma", deg_to_rad(float(cfg.width_deg)) / 2.3548)
	material.set_shader_parameter(
		"glow_scroll", Vector2(float(cfg.scroll_rad_s[0]), float(cfg.scroll_rad_s[1]))
	)
	material.set_shader_parameter("glow_intensity", float(cfg.intensity))
	material.set_shader_parameter("glow_end_gain", float(cfg.target_end_gain))


## Cloud drift in metres at the shaders' time `t`: the drift handed to the
## shader last, moved on by the wind it was handed with.
func drift_at(t: float) -> Vector2:
	if _drift_t0 < 0.0:
		return _drift
	var rollover := ShaderClock.rollover_s()
	var dt := fposmod(t - _drift_t0, rollover)
	if dt > rollover * 0.5:
		dt = 0.0
	return _drift + _drift_wind * dt


func _advance_drift(t: float) -> void:
	_drift = drift_at(t)
	_drift_t0 = t
	_drift_wind = wind


## A seamless 512² noise texture from [frequency, octaves, seed].
static func noise_texture(spec: Array) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.frequency = float(spec[0])
	noise.fractal_octaves = int(spec[1])
	noise.seed = int(spec[2])
	var tex := NoiseTexture2D.new()
	tex.width = NOISE_SIDE
	tex.height = NOISE_SIDE
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = noise
	return tex


## Tiling round billows: bright in the middle of each, dark between them.
static func puff_texture(spec: Array) -> NoiseTexture3D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.frequency = float(spec[0])
	noise.fractal_octaves = int(spec[1])
	noise.seed = int(spec[2])
	var tex := NoiseTexture3D.new()
	tex.width = PUFF_SIDE
	tex.height = PUFF_SIDE
	tex.depth = PUFF_SIDE
	tex.seamless = true
	tex.invert = true
	tex.noise = noise
	return tex


func _measure_time() -> void:
	if is_inside_tree():
		await ShaderClock.measure(self)


## Unit vector to the celestial pole: due north, as high as the latitude.
static func pole(latitude_deg: float) -> Vector3:
	return SkyLights.direction(latitude_deg, 0.0)


## Turn of the star sphere about the pole after `gmin` game minutes, in
## radians: 15° per hour, westward. A star-space direction s is seen at
## s.rotated(pole, star_angle); the shader applies the inverse.
static func star_angle(gmin: float) -> float:
	return -fmod(deg_to_rad(15.0 * gmin / 60.0), TAU * 1000.0)
