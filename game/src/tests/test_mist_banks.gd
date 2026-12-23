extends TestCase
## Mist in hollows and clouds on heights: when, where and how many.

const CFG := {
	"cell_m": 50.0,
	"radius_m": 300.0,
	"count": 12,
	"hollow_m": 2.0,
	"height_m": 10.0,
	"width_m": [40.0, 80.0],
	"mist_high_m": [6.0, 12.0],
	"cloud_high_m": [20.0, 40.0],
	"density": 0.5,
	"near_m": 20.0,
	"drift_m": 30.0,
	"period_s": 100.0,
	"hours": [[5.0, 8.0, 1.0], [22.0, 23.5, 0.5]],
	"fade_h": 1.0,
	"cloud_cover": [0.5, 0.9]
}
const NOW := {"horizon": Color.WHITE, "sun_colour": Color.WHITE, "sun_dir": Vector3(0, 1, 0)}


## A valley along z at x = 0 and a ridge at x = 400.
static func _ground(x: float, _z: float) -> float:
	return minf(absf(x), 200.0) * 0.2 + 60.0 * maxf(0.0, 1.0 - absf(x - 400.0) / 100.0)


func _banks() -> MistBanks:
	var m := MistBanks.new()
	var dry := func(_p: Vector3) -> float: return 0.0
	check(m.setup(CFG, _ground, dry, 1.0, false), str(m.errors))
	return m


func _places(m: MistBanks) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in m.multimesh.visible_instance_count:
		out.append(m.multimesh.get_instance_transform(i).origin)
	return out


func test_strength_follows_the_hours_also_over_midnight() -> void:
	var hours: Array = CFG.hours
	check_near(MistBanks.hour_strength(6.0, hours, 1.0), 1.0, 1e-6)
	check_near(MistBanks.hour_strength(8.5, hours, 1.0), 0.5, 1e-6, "fading out")
	check_near(MistBanks.hour_strength(12.0, hours, 1.0), 0.0, 1e-6)
	check_near(MistBanks.hour_strength(0.0, hours, 1.0), 0.25, 1e-6, "past midnight")


func test_clear_noon_shows_nothing() -> void:
	var m := _banks()
	m.light(12.0, 0.1, true, NOW)
	check(not m.visible)
	m.free()


func test_dawn_mist_lies_in_the_hollow_only() -> void:
	var m := _banks()
	m.light(6.0, 0.1, true, NOW)
	m.follow(Vector3.ZERO)
	var n := m.multimesh.visible_instance_count
	check(n > 0 and n <= int(CFG.count), "%d banks" % n)
	for k in m._shown.size():
		var place: Array = m._shown[k]
		if int(place[0]) == MistBanks.HOLLOW:
			var at: Vector3 = place[1]
			check(absf(at.x) < 60.0 or absf(absf(at.x) - 300.0) < 60.0, "in a hollow: %s" % at)
	m.light(6.0, 0.1, false, NOW)
	check(not m.visible, "weather without mist")
	m.free()


func test_clouds_hang_on_the_ridge_under_a_covered_sky() -> void:
	var m := _banks()
	m.light(12.0, 1.0, true, NOW)
	m.follow(Vector3(400, 0, 0))
	check(m.multimesh.visible_instance_count > 0, "clouds")
	for place: Array in m._shown:
		if int(place[0]) == MistBanks.HEIGHT:
			check(absf((place[1] as Vector3).x - 400.0) < 100.0, "on the ridge")
	m.free()


func test_missing_numbers_are_named() -> void:
	var m := MistBanks.new()
	check(not m.setup({"cell_m": 10.0}, _ground, _ground, 1.0, false))
	check(m.errors.has("mist: missing radius_m"), str(m.errors))
	m.free()


func test_far_clouds_have_their_own_hours_reach_and_light() -> void:
	var cfg := CFG.duplicate()
	var far := {"height_hours": [[5.0, 7.0, 0.8]], "height_reach_m": 150.0, "lit": 1.0, "lift": 0.0}
	cfg.merge(far, true)
	var m := MistBanks.new()
	var dry := func(_p: Vector3) -> float: return 0.0
	check(m.setup(cfg, _ground, dry, 1.0, true), str(m.errors))
	var mat := m.material_override as ShaderMaterial
	check_eq(mat.shader.resource_path, MistBanks.SHADER_FAR, "drawn before the haze")
	m.light(6.0, 0.1, false, NOW)
	check_near(m.height_strength, 0.8, 1e-6, "in the morning under a clear sky")
	m.follow(Vector3(400, 0, 0))
	check(m.multimesh.visible_instance_count > 0, "on the ridge")
	var dusk := {"horizon": Color.BLUE, "sun_colour": Color.RED, "sun_dir": Vector3(0, 1, 0)}
	m.light(6.0, 0.1, false, dusk)
	var colour: Color = mat.get_shader_parameter("colour")
	check(colour.r > colour.b, "lit by the sun, not the haze")
	m.light(12.0, 0.1, false, NOW)
	check(not m.visible, "gone at a clear noon")
	m.free()
