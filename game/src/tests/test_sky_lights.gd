extends TestCase
## SkyRamp interpolation and filling, SkyLights directions, energies and
## the one-shadow rule (T-08-6) with test values and on the loaded content.

const CLOCK := {
	"gmin_real_s": 1.0,
	"start_gmin": 0,
	"latitude_deg": 40.0,
	"sun_declination_deg": 10.0,
	"solar_noon_h": 12.0,
	"night_below_deg": -10.0,
	"golden_from_deg": 0.0,
	"day_from_deg": 6.0,
	"moon_cycle_days": 4,
	"moon_phase_at_start": 0.0,
	"moon_declination_deg": -10.0,
}
const SKY := {
	"ramp":
	[
		{
			"elev_deg": -10,
			"zenith": "#000000",
			"horizon": "#202020",
			"sun_energy": 0,
			"ambient_energy": 0.2
		},
		{
			"elev_deg": 0,
			"zenith": "#404040",
			"horizon": "#FF0000",
			"horizon_sun": "#00FF00",
			"sun_colour": "#FF8000",
			"sun_energy": 1.0,
			"ambient_energy": 0.6
		},
		{
			"elev_deg": 40,
			"zenith": "#0000FF",
			"horizon": "#FFFFFF",
			"sun_colour": "#FFFFFF",
			"sun_energy": 3.0,
			"ambient_energy": 1.0
		},
	],
	"moon_colour": "#8080FF",
	"moon_energy_base": 0.02,
	"moon_energy_illum": 0.2,
	"moon_cloud_dim": 0.5,
	"sun_shadow_above_deg": -2,
	"overcast_sun_dim": 0.75,
	"overcast_colour": "#808080",
}


func _rig(clock_cfg: Dictionary, sky_cfg: Dictionary) -> SkyLights:
	var clock := GameClock.new()
	clock.configure(clock_cfg)
	var lights := SkyLights.new()
	lights.add_child(clock)
	check(lights.setup(clock, sky_cfg), "setup: %s" % [lights.errors])
	return lights


func test_ramp_interpolates_and_holds_at_the_ends() -> void:
	var r := SkyRamp.new()
	check(r.setup(SKY.ramp), "valid ramp: %s" % [r.errors])
	check_near(float(r.at(20.0).sun_energy), 2.0, 1e-9, "halfway energy")
	check_near(float(r.at(-5.0).ambient_energy), 0.4, 1e-9, "halfway ambient")
	check(
		(r.at(20.0).zenith as Color).is_equal_approx(Color.html("#404040").lerp(Color.BLUE, 0.5)),
		"halfway zenith"
	)
	check_eq(r.at(-60.0).zenith, Color.html("#000000"), "held below the first row")
	check_near(float(r.at(80.0).sun_energy), 3.0, 1e-9, "held above the last row")


func test_ramp_fills_missing_colours() -> void:
	var r := SkyRamp.new()
	r.setup(SKY.ramp)
	check_eq(r.rows[0].sun_colour, Color.html("#FF8000"), "sun colour from the row above")
	check_eq(r.rows[0].horizon_sun, Color.html("#202020"), "no own sun colour: plain horizon")
	check_eq(r.rows[2].horizon_sun, Color.html("#FFFFFF"), "toward-sun horizon = own sun colour")
	check_eq(r.rows[1].horizon_sun, Color.html("#00FF00"), "given toward-sun horizon kept")
	var top := SkyRamp.new()
	var rows: Array = SKY.ramp.duplicate(true)
	rows[2].erase("sun_colour")
	top.setup(rows)
	check_eq(top.rows[2].sun_colour, Color.html("#FF8000"), "top row takes the one below")


func test_ramp_errors() -> void:
	var r := SkyRamp.new()
	var rows: Array = SKY.ramp.duplicate(true)
	rows[1].zenith = "blue"
	check(not r.setup(rows), "bad colour refused")
	rows = SKY.ramp.duplicate(true)
	rows[2].elev_deg = -20
	check(not r.setup(rows), "falling elevations refused")
	rows = SKY.ramp.duplicate(true)
	rows[1].erase("sun_colour")
	rows[2].erase("sun_colour")
	check(not r.setup(rows), "no sun colour refused")
	var lights := SkyLights.new()
	var bad: Dictionary = SKY.duplicate(true)
	bad.moon_colour = "x"
	check(not lights.setup(null, bad), "bad moon colour refused")
	check(not lights.setup(null, {}), "missing group refused")
	lights.free()


func test_directions() -> void:
	check(SkyLights.direction(0.0, 0.0).is_equal_approx(Vector3(0, 0, -1)), "north")
	check(SkyLights.direction(0.0, 90.0).is_equal_approx(Vector3(1, 0, 0)), "east")
	check(SkyLights.direction(90.0, 123.0).is_equal_approx(Vector3.UP), "zenith")
	var lights := _rig(CLOCK, SKY)
	lights.apply(9.0 * 60.0)
	var clock: GameClock = lights.get_child(3)
	var toward := SkyLights.direction(clock.sun_elevation_deg(9.0), clock.sun_azimuth_deg(9.0))
	check(lights.sun.basis.z.is_equal_approx(toward), "sun light shines away from the sun")
	check(toward.x > 0.0 and toward.y > 0.0, "morning sun is east and up")
	lights.free()


func test_energies_and_colours() -> void:
	var lights := _rig(CLOCK, SKY)
	var clock: GameClock = lights.get_child(3)
	lights.apply(12.0 * 60.0)
	var r := lights.ramp.at(clock.sun_elevation_deg(12.0))
	check_near(lights.sun.light_energy, float(r.sun_energy), 1e-6, "noon sun energy from the ramp")
	check_eq(lights.sun.light_color, r.sun_colour)
	lights.cloud_cover = 1.0
	lights.apply(12.0 * 60.0)
	check_near(lights.sun.light_energy, float(r.sun_energy) * 0.25, 1e-6, "overcast dims the sun")
	# A 4-day cycle from phase 0: full on day 3 at 00:00, high in the south.
	lights.cloud_cover = 0.0
	var full := 2.0 * GameClock.GMIN_PER_DAY
	lights.apply(full)
	check_near(clock.moon_phase(full), 0.5, 1e-9, "full moon on day 3, 00:00")
	check(clock.moon_elevation_deg(0.0, 0.5) > 0.0, "and it is up")
	check_near(lights.moon.light_energy, 0.22, 1e-6, "full moon energy = base + illum")
	check_eq(lights.moon.light_color, Color.html("#8080FF"))
	lights.cloud_cover = 1.0
	lights.apply(full)
	check_near(lights.moon.light_energy, 0.11, 1e-6, "clouds dim the moon")
	lights.apply(full + 12.0 * 60.0)
	check_eq(lights.moon.light_energy, 0.0, "no moonlight while it is down")
	lights.free()


func test_the_lights_turn_between_game_minutes() -> void:
	var lights := _rig(CLOCK, SKY)
	var toward := func() -> Vector3: return lights.sun.basis.z
	lights.turn(9.0 * 60.0)
	var from: Vector3 = toward.call()
	lights.turn(9.0 * 60.0 + 0.5)
	var half: Vector3 = toward.call()
	lights.turn(9.0 * 60.0 + 1.0)
	var to: Vector3 = toward.call()
	check(half.distance_to(from) > 1e-4, "it moves within a minute")
	check_near(half.angle_to(from), to.angle_to(from) * 0.5, 1e-4, "halfway after half of it")
	lights.free()


func _one_shadow_over_a_day(lights: SkyLights, label: String) -> void:
	var bad := 0
	for m in int(GameClock.GMIN_PER_DAY):
		lights.apply(float(m))
		if int(lights.sun.shadow_enabled) + int(lights.moon.shadow_enabled) != 1:
			bad += 1
	check_eq(bad, 0, "%s: minutes without exactly one shadow light" % label)


func test_one_shadow_light_at_any_time() -> void:
	# T-08-6: sweep 24 h at one-minute steps.
	var lights := _rig(CLOCK, SKY)
	_one_shadow_over_a_day(lights, "test values")
	lights.apply(12.0 * 60.0)
	check(lights.sun.shadow_enabled and not lights.moon.shadow_enabled, "sun casts by day")
	lights.apply(0.0)
	check(lights.moon.shadow_enabled and not lights.sun.shadow_enabled, "moon casts by night")
	lights.free()


func test_one_shadow_light_on_the_content() -> void:
	var sky := ContentDB.tuning("sky")
	if not check(not sky.is_empty(), "content has a sky group"):
		return
	var lights := _rig(ContentDB.tuning("clock"), sky)
	_one_shadow_over_a_day(lights, "content")
	lights.free()


func test_preset_shadows_reach_both_lights() -> void:
	var lights := _rig(CLOCK, SKY)
	lights.set_shadows(2, 60.0)
	for light: DirectionalLight3D in [lights.sun, lights.moon]:
		check_eq(
			light.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "2 cascades"
		)
		check_eq(light.directional_shadow_max_distance, 60.0, "distance")
		check(not light.directional_shadow_blend_splits, "no blending unless asked for")
	lights.use_preset({})
	check_eq(lights.sun.directional_shadow_max_distance, 60.0, "no preset: unchanged")
	lights.use_preset({"shadow_cascades": 4, "shadow_distance_m": 150, "shadow_blend": true})
	check_eq(lights.moon.directional_shadow_max_distance, 150.0, "the preset's distance")
	check(lights.sun.directional_shadow_blend_splits, "cascades blend into each other")
	check_eq(lights.sun.light_angular_distance, 0.0, "sharp unless asked for")
	lights.use_preset({"sun_width_deg": 0.5})
	check_near(lights.sun.light_angular_distance, 0.5, 1e-6, "as wide as the sun")
	check_eq(SkyLights.shadow_mode(1), DirectionalLight3D.SHADOW_ORTHOGONAL, "1 cascade")
	check_eq(SkyLights.shadow_mode(4), DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "4 cascades")
	lights.free()


func test_cascade_splits_follow_the_shadow_settings() -> void:
	var lights := _rig(CLOCK, SKY)
	lights.set_shadows(1, 40.0)
	check_eq(lights.cascade_splits_m(), PackedFloat32Array(), "one cascade: no split")
	lights.set_shadows(2, 60.0)
	check_eq(lights.cascade_splits_m().size(), 1, "two cascades: one split")
	lights.set_shadows(4, 200.0)
	var s := lights.cascade_splits_m()
	check_eq(s.size(), 3, "four cascades: three splits")
	check_near(s[2], lights.sun.directional_shadow_split_3 * 200.0, 1e-4, "last split")
	check(s[0] < s[1] and s[1] < s[2], "ascending")
	lights.free()


func test_the_strongest_worlds_light_the_night() -> void:
	var cfg := {"energy": 1.0, "eye": 0.3, "colour": "#8080FF", "own_colour": 0.5}
	var of := func(lux: Array) -> Dictionary:
		var all: Array[Dictionary] = []
		for l: float in lux:
			all.append({"id": "w", "dir": Vector3.UP, "lux": l, "colour": Color.RED})
		return SkyLights.share(all, cfg)
	var s: Dictionary = of.call([1000.0])
	check_near(s.first, 1.0, 1e-5, "one world: all its light from one side")
	check_near(s.shadow, 1.0, 1e-5, "with full shadows")
	s = of.call([100000.0, 1.0])
	check(s.strength > 3.5 and s.strength < 4.5, "a hundred times the light: four times as bright")
	s = of.call([500.0, 499.9, 100.0])
	check_near(s.first, s.second, 1e-3, "two as strong as each other")
	check(s.shadow < 1e-3, "no shadows while they change places")
	check_near(s.first + s.second + s.rest, s.strength, 1e-5, "no light is lost")
	s = of.call([])
	check_eq(s.first, 0.0, "nobody up there")
	check((s.colours[0] as Color).is_equal_approx(Color.html("#8080FF")), "the night's own colour")


func test_with_worlds_the_night_light_comes_from_them() -> void:
	var sky := SKY.duplicate()
	var shine := {"energy": 1.0, "eye": 0.3, "colour": "#8080FF", "own_colour": 0.5}
	var big := {"id": "big", "radius_deg": 10, "period_days": 90, "start_deg": 180}
	big.merge({"declination_deg": 5, "albedo": 0.5, "shine": "#FF8000"})
	sky["worlds"] = {"planetshine": shine, "list": [big]}
	var lights := _rig(CLOCK, sky)
	var w := SkyWorlds.new()
	w._clock = lights._clock
	w._list = [big]
	lights.worlds = w
	lights.apply(0.0)
	check(
		lights.moon.light_energy > 0.9, "a full world at midnight: %.2f" % lights.moon.light_energy
	)
	check(lights.moon.basis.z.is_equal_approx(w.direction(big, 0.0)), "from where it stands")
	check(lights.moon.light_color.r > lights.moon.light_color.b * 0.9, "in its colour")
	check(lights.moon.light_specular < 0.5, "without a hot spot on water")
	lights.apply(720.0)
	check_eq(lights.moon.light_energy, 0.0, "by day nobody sees it")
	check(not lights.second.visible, "and it costs nothing")
	lights.free()
