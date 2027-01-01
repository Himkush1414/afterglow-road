extends TestCase
## Breath puffs (10 §2 rule 9, Q-184): one puff per breath period while the
## air is below the threshold, the first at once; none in warm air.

var _cfg: Dictionary
var _b: BreathPuffs


func before_each() -> void:
	_cfg = ContentDB.tuning("breath")
	_b = BreathPuffs.new()
	tree.root.add_child(_b)
	check(_b.setup(_cfg), "breath tuning")


func after_each() -> void:
	_b.free()


func test_cold_rule() -> void:
	var below := float(_cfg.below_c)
	check(_b.is_cold(below - 0.1), "below: cold")
	check(not _b.is_cold(below), "at the threshold: not")
	var bare := BreathPuffs.new()
	check(not bare.is_cold(-50.0), "unconfigured: never")
	bare.free()


func test_starting_cold_puffs_at_once() -> void:
	_b.cold = true
	check(_b.tick(0.01), "first tick in cold air")


func test_puffs_once_per_breath_while_cold() -> void:
	var every := float(_cfg.every_s)
	check(not _b.tick(every * 2.0), "warm: no puff")
	_b.cold = true
	check(_b.tick(0.01), "first cold breath at once")
	check(not _b.tick(every * 0.5), "not before the period")
	check(_b.tick(every * 0.5), "next breath after the period")
	check_eq(_b.puffs, 2)
	_b.cold = false
	check(not _b.tick(every * 3.0), "warm again: none")
	check_eq(_b.puffs, 2)


func test_a_puff_is_lit_like_the_rest() -> void:
	var mat := (_b.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	check(mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED, "no lamp in the dark")


func test_a_puff_is_torn_and_goes_with_the_wind() -> void:
	var img := BreathPuffs.wisp()
	var last := BreathPuffs.WISP_PX - 1
	var thick := 0
	var thin := 0
	for y in BreathPuffs.WISP_PX:
		check(img.get_pixel(0, y).a < 0.02 and img.get_pixel(last, y).a < 0.02, "no edge at %d" % y)
		for x in range(last / 3, 2 * last / 3):
			var a := img.get_pixel(x, y).a
			if absi(y - last / 2) < last / 6:
				thick += int(a > 0.3)
				thin += int(a < 0.15)
	check(thick > 10 and thin > 10, "thick and thin places: %d, %d" % [thick, thin])
	var pm := _b.process_material as ParticleProcessMaterial
	_b.carry(Vector2(3.0, 0.0))
	check(pm.gravity.x > 1.0, "downwind")
	var fresh := pm.gravity.x
	_b.carry(Vector2(100.0, 0.0))
	check(pm.gravity.x < fresh * 4.0, "a storm has a limit")
