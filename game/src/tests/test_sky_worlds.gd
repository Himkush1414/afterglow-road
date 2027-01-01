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
	var w := _worlds([SMALL, BIG])
	var sun := SkyLights.direction(w._clock.sun_elevation_deg(1.0), w._clock.sun_azimuth_deg(1.0))
	var lamp := w.lamp(60.0, sun)
	check((lamp.dir as Vector3).distance_to(w.direction(BIG, 60.0)) < 1e-5, "the big one")
	check(lamp.light > 0.5, "it is full and high: %.2f" % lamp.light)
	check_near(w.lamp(60.0 + 12.0 * 60.0, sun).light, 0.0, 0.05, "below the land it gives none")
	w._clock.free()
