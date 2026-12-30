extends TestCase
## The rock below falling water: its shape and what the water does on it.


func test_it_goes_down_from_the_crest_into_the_pool() -> void:
	var bed := FallBed.new(5.0, 6.0, 11)
	check(bed.rock_at(0.0, -1.5) < 0.6, "below the water before the crest")
	check(bed.rock_at(0.0, -1.5) > -1.0, "but not far")
	check(bed.rock_at(0.0, bed.run_m + 2.9) < -6.0, "under the pool at its end")
	check(bed.run_m > 0.5 and bed.run_m < 6.0, "steep: %.1f m on 6 m" % bed.run_m)


func test_shoulders_hold_the_water() -> void:
	var bed := FallBed.new(5.0, 6.0, 11)
	var middle := 0.0
	var side := 0.0
	for i in 20:
		middle += bed.rock_at(-1.5 + 0.15 * i, -1.6) / 20.0
		side += bed.rock_at(3.1, -1.6 + 0.02 * i) / 20.0
	check(side > middle + 0.2, "higher beside the water: %.2f over %.2f" % [side, middle])


func test_boulders_lie_in_the_banks() -> void:
	var bank := func(x: float, run: float) -> float: return 0.5 + absf(x) * 0.1 - run * 0.4
	var bare := FallBed.new(5.0, 6.0, 11)
	var bed := FallBed.new(5.0, 6.0, 11, bank)
	var out := 0
	var under := 0
	for i in 60:
		for side: float in [-1.0, 1.0]:
			var x := side * (3.8 + (i % 10) * 0.4)
			var run := -1.0 + (i / 10) * 0.8
			out += int(bed.rock_at(x, run) > float(bank.call(x, run)))
			under += int(bare.rock_at(x, run) > float(bank.call(x, run)))
	check(out > under + 8, "%d places with rock, %d without banks" % [out, under])
	check(out < 100, "ground between them (%d of 120)" % out)
	check_eq(bed.wet_at(0.0), 1.0, "wet under the water")
	check_eq(bed.wet_at(4.0), 0.0, "dry in the bank")


func test_the_same_seed_makes_the_same_rock() -> void:
	var one := FallBed.new(4.0, 3.0, 5)
	var same := FallBed.new(4.0, 3.0, 5)
	var other := FallBed.new(4.0, 3.0, 6)
	check_eq(one.rock_at(0.7, 0.4), same.rock_at(0.7, 0.4), "same")
	check(one.rock_at(0.7, 0.4) != other.rock_at(0.7, 0.4), "another")


func test_the_grid_follows_the_rock() -> void:
	var bed := FallBed.new(4.0, 3.0, 5)
	var x := bed.mesh().get_aabb()
	check_near(x.size.x, 4.0 + 2.0 * FallBed.SIDE_M, 0.01, "as wide as water and shoulders")
	check_eq(bed.height(100.0, 0.0), -INF, "nothing beside it")
	check_near(bed.height(0.0, -1.0), bed.rock_at(0.0, -1.0), 0.4, "close to the rock itself")


func test_water_goes_round_what_stands_in_it() -> void:
	var post := func(x: float, z: float) -> float:
		return 0.8 if absf(x - 0.2) < 0.45 and z < -0.3 and z > -1.4 else -0.2 + minf(z, 0.0) * 0.4
	var paths := Falls.paths_of(4.0, 3.0, post, 20)
	var dry := 0
	var wet := 0
	for path in paths:
		for look in Falls.look_of(path):
			dry += int(look.x < 0.2)
			wet += int(look.x > 0.8)
	check(dry > 0, "the post stays dry")
	check(wet > dry * 5, "the rest is water: %d to %d" % [wet, dry])


func test_water_bursts_where_it_lands() -> void:
	var step := func(_x: float, z: float) -> float: return -0.2 if z > -0.2 else -2.0
	var look := Falls.look_of(Falls.paths_of(4.0, 4.0, step, 8)[4])
	var most := 0.0
	for p in look:
		most = maxf(most, p.y)
	check(most > 0.6, "white on the tread: %.2f" % most)
	check(look[1].y < 0.05, "clear at the crest")


func test_enlarged_rock_has_fewer_boulders_in_the_water() -> void:
	var natural := FallBed.new(8.0, 20.0, 5)
	var enlarged := FallBed.new(8.0, 20.0, 5, Callable(), 4.0)
	check(enlarged._boulders.size() < natural._boulders.size(), "fewer than in natural size")
	check(enlarged._boulders.size() >= 3, "but still some at the crest and in the pool")
