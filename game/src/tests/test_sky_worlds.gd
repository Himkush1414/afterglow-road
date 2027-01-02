extends TestCase
## Tests for the planets and moons in the sky: paths, phases and order.

const CLOCK := {
	"gmin_real_s": 2.0,
	"start_gmin": 480,
	"latitude_deg": 50,
	"sun_declination_deg": 12,
	"solar_noon_h": 13,
	"night_below_deg": -6,
	"golden_from_deg": -6,
	"day_from_deg": 10,
	"moon_cycle_days": 8,
	"moon_phase_at_start": 0.375,
	"moon_declination_deg": -12,
}
const DAY := 1440.0
const BIG := {
	"id": "big",
	"kind": "gas",
	"face": 0,
	"radius_deg": 20,
	"period_days": 100,
	"start_deg": 180,
	"declination_deg": -15,
	"turns_in_h": 12,
}
const SMALL := {
	"id": "small",
	"kind": "rock",
	"face": 1,
	"radius_deg": 1,
	"round": "big",
	"distance_deg": 30,
	"period_days": 2,
	"start_deg": 90,
}


func _worlds(list: Array) -> SkyWorlds:
	var clock := GameClock.new()
	clock.configure(CLOCK)
	var w := SkyWorlds.new()
	w._clock = clock
	w._list = list
	return w


func test_a_world_opposite_the_sun_is_highest_half_a_day_after_it() -> void:
	var w := _worlds([BIG])
	var highest := w.at(60.0)[0]  # 13 h is noon, so 1 h is the middle of the night
	check(highest.dir.y > w.at(0.0)[0].dir.y, "higher than an hour before")
	check(highest.dir.y > w.at(120.0)[0].dir.y, "higher than an hour after")
	var sun := SkyLights.direction(w._clock.sun_elevation_deg(1.0), w._clock.sun_azimuth_deg(1.0))
	check(highest.dir.dot(sun) < -0.9, "it looks at the sun: full")
	w._clock.free()


func test_a_world_goes_round_us_in_its_period() -> void:
	var w := _worlds([BIG])
	var a: Vector3 = w.at(60.0)[0].dir
	check_near(rad_to_deg(a.angle_to(w.at(60.0 + DAY)[0].dir)), 3.48, 0.1, "a day on: a little on")
	check(a.angle_to(w.at(60.0 + 50.0 * DAY)[0].dir) > 1.5, "half its period: elsewhere")
	check(a.angle_to(w.at(60.0 + 100.0 * DAY)[0].dir) < 0.001, "its period: back again")
	w._clock.free()


func test_a_small_world_passes_before_and_behind_the_big_one() -> void:
	var w := _worlds([SMALL, BIG])
	var before := 0
	var behind := 0
	for k in 48:
		var found := w.at(60.0 + k * 60.0)
		check_eq(found.size(), 2, "both are there")
		var big := found[0] if found[0].id == "big" else found[1]
		var small := found[1] if found[0].id == "big" else found[0]
		var away := rad_to_deg((small.dir as Vector3).angle_to(big.dir))
		check(away < 50.0, "it stays with the big one: %.1f" % away)
		if found[0].id == "small":
			behind += 1
			check(small.radius < deg_to_rad(1.0), "farther away it looks smaller")
		else:
			before += 1
			check(small.radius >= deg_to_rad(1.0), "nearer it looks larger")
	check(before > 15 and behind > 15, "half of its way before, half behind")
	w._clock.free()


func test_worlds_turn_about_themselves_and_move_without_jumps() -> void:
	var w := _worlds([BIG, SMALL])
	var last := w.at(0.0)
	for g in range(1, 3000):
		var now := w.at(float(g))
		for b in now:
			for a in last:
				if a.id == b.id:
					check(
						(a.dir as Vector3).angle_to(b.dir) < 0.012,
						"no jump of %s at %d" % [b.id, g]
					)
		last = now
	check_near(
		w.at(720.0)[0].spin if w.at(720.0)[0].id == "big" else w.at(720.0)[1].spin,
		TAU,
		1e-4,
		"one turn"
	)
	w._clock.free()


func test_the_shader_gets_the_nearest_world_last() -> void:
	var w := _worlds([SMALL, BIG])
	var m := ShaderMaterial.new()
	w.show(m, 60.0)
	w.show(m, 61.0)
	check_eq(m.get_shader_parameter("world_count"), 2, "both")
	var from: Array = m.get_shader_parameter("prev_worlds")
	var to: Array = m.get_shader_parameter("next_worlds")
	var at_60 := w.at(60.0)
	var at_61 := w.at(61.0)
	for i in 2:
		check((Vector3(from[i].x, from[i].y, from[i].z)).distance_to(at_60[i].dir) < 1e-5, "from")
		check((Vector3(to[i].x, to[i].y, to[i].z)).distance_to(at_61[i].dir) < 1e-5, "to")
	w._clock.free()


func test_the_largest_full_world_lights_the_night() -> void:
	var big := BIG.duplicate()
	big.merge({"albedo": 0.5, "shine": "#FF8000"})
	var near := {
		"id": "near",
		"kind": "rock",
		"face": 1,
		"radius_deg": 2,
		"period_days": 20,
		"start_deg": 150,
		"declination_deg": 0,
		"albedo": 0.2,
		"shine": "#808080",
	}
	var w := _worlds([SMALL, near, big])
	var sun := SkyLights.direction(w._clock.sun_elevation_deg(1.0), w._clock.sun_azimuth_deg(1.0))
	var all := w.lights(60.0, sun)
	check_eq(all.size(), 2, "the one that goes round another is too small")
	check_eq(all[0].id, "big", "the strongest first")
	check((all[0].dir as Vector3).distance_to(w.direction_of("big", 60.0)) < 1e-5, "where it is")
	check(all[0].lux > 50.0 * all[1].lux, "a hundred times the disc, and it sends more back")
	check_eq(w.lights(60.0 + 12.0 * 60.0, -sun).size(), 0, "below the land they give none")
	w._clock.free()


func test_phases_give_the_light_of_a_ball() -> void:
	check_near(SkyWorlds.phase(Vector3.UP, Vector3.DOWN), 1.0, 1e-5, "full")
	check_near(SkyWorlds.phase(Vector3.UP, Vector3.RIGHT), 1.0 / PI, 1e-5, "half: a third")
	check_near(SkyWorlds.phase(Vector3.UP, Vector3.UP), 0.0, 1e-5, "new")
	# our own moon: 0.26 degrees, sends back 0.12: about a quarter of a lux
	check_near(SkyWorlds.SUN_LUX * 0.12 * pow(sin(deg_to_rad(0.26)), 2.0), 0.24, 0.01, "moon")


func test_planets_light_the_night_sky() -> void:
	var cfg := {"energy": 2.0, "sky_least": 0.8, "sky_most": 1.6, "sky_tint": 0.5}
	var c := Color(0.1, 0.1, 0.2)
	var full := {"strength": 4.0, "colour": Color(1.0, 0.5, 0.5)}
	check_eq(SkyDome.planet_lit(c, full, cfg, 0.0), c, "not by day")
	check_eq(SkyDome.planet_lit(c, {}, cfg, 1.0), c, "not without planets")
	var lit := SkyDome.planet_lit(c, full, cfg, 1.0)
	check_near(lit.r, 0.16, 1e-5, "brighter")
	check_near(lit.g, 0.12, 1e-5, "and tinted by them")
	var none := SkyDome.planet_lit(c, {"strength": 0.0, "colour": Color.RED}, cfg, 1.0)
	check_near(none.r, 0.08, 1e-5, "darker while none is up")


func test_the_sun_grows_and_shrinks_over_the_year() -> void:
	var cfg := {"radius_deg": 0.6, "swing": 0.1, "year_days": 20}
	check_near(SkyDome.sun_radius(0.0, cfg), 0.66, 1e-5, "nearest")
	check_near(SkyDome.sun_radius(10.0 * GameClock.GMIN_PER_DAY, cfg), 0.54, 1e-5, "farthest")


func test_the_land_is_calm_at_night() -> void:
	check_eq(SkyDome.look_most([0.5, 0.8, 0.7, 0.6], 0.0).x, 2.0, "no limit by day")
	check_eq(SkyDome.look_most([], 1.0).x, 2.0, "none without the numbers")
	var most := SkyDome.look_most([0.5, 0.8, 0.7, 0.6], 1.0)
	check(most.is_equal_approx(Vector4(0.5, 0.8, 0.7, 0.6)), "the numbers at night")


func test_a_world_beside_ours_rises_and_sets_but_keeps_its_place_by_the_sun() -> void:
	var near := {
		"id": "near",
		"kind": "gas",
		"face": -2,
		"radius_deg": 27,
		"near": 1.0,
		"start_deg": 284,
		"sway_deg": 8,
		"sway_days": 50,
		"declination_deg": -3,
	}
	var w := _worlds([near])
	for day: int in [0, 9, 200]:
		var up := 0
		var highest := -1.0
		var at_h := 0.0
		for h in 24:
			var y: float = w.at(day * DAY + h * 60.0)[0].dir.y
			up += int(y > 0.0)
			if y > highest:
				highest = y
				at_h = float(h)
		check(up > 9 and up < 14, "day %d: up for %d hours, then it sets" % [day, up])
		check(at_h >= 6.0 and at_h <= 10.0, "day %d: highest in the morning, %d h" % [day, at_h])
	var m := ShaderMaterial.new()
	w.show(m, 0.0)
	check_eq(m.get_shader_parameter("world_near"), PackedFloat32Array([1.0]), "told how near")
	w._clock.free()
