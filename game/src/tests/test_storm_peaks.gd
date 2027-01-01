extends TestCase
## Storms on far mountains: clouds round every top, strikes that keep away
## from the viewer, and thunder only for those who are near enough.

const CFG := {
	"places": [{"at": [0, 0], "y": 900, "r_m": 500}, {"at": [9000, 0], "y": 700, "r_m": 400}],
	"clouds": 10,
	"width_m": [400, 800],
	"high_m": [100, 200],
	"lift_m": [-50, 50],
	"colour": "#667788",
	"dark": 0.5,
	"lit": 0.3,
	"haze": 0.2,
	"density": 0.9,
	"drift_m": 100.0,
	"period_s": 100.0,
	"soft_m": 40.0,
	"near_m": 300.0,
	"interval_s": [2.0, 4.0],
	"flash_s": 0.5,
	"flash_m": 500.0,
	"bolt_m": [200, 400],
	"clear_m": 1500.0,
	"hear_m": 5000.0,
}

var _s: StormPeaks


func before_each() -> void:
	_s = StormPeaks.new()
	_s.setup(CFG, func(p: Vector3) -> Vector3: return p, 1.0)


func after_each() -> void:
	_s.free()


func test_clouds_hang_round_every_top() -> void:
	check_eq(_s.clouds.multimesh.instance_count, 20)
	var where := _s.places(10)
	for i in where.size():
		var top := Vector3(0, 900, 0) if i < 10 else Vector3(9000, 700, 0)
		var at := where[i].origin
		check(Vector2(at.x - top.x, at.z - top.z).length() <= 500.0, "cloud %d" % i)
		check(absf(at.y - top.y) <= 50.0, "height of cloud %d" % i)


func test_a_strike_never_falls_near_the_viewer() -> void:
	for eye: Vector3 in [Vector3(300, 0, 0), Vector3(8000, 0, 0)]:
		for i in 40:
			_s.advance(4.1, eye)
			var gap := Vector2(_s.struck_at.x - eye.x, _s.struck_at.z - eye.z).length()
			check(gap > 1500.0, "strike %d m away" % gap)


func test_the_light_of_a_strike_goes_out() -> void:
	check(_s.glow(0.0) > 0.9)
	check_eq(_s.glow(0.5), 0.0)
	check_eq(_s.glow(-1.0), 0.0)
	_s.advance(4.1, Vector3.ZERO)
	check(_s.bolt.visible, "lit when it strikes")


func test_the_clouds_take_the_light_of_the_sky() -> void:
	_s.light({"horizon": Color.WHITE, "sun_colour": Color.WHITE, "sun_dir": Vector3.UP})
	var m := _s.clouds.material_override as ShaderMaterial
	var c: Color = m.get_shader_parameter("colour")
	check(c.b > c.r and c.b < 0.8, "dark and blue: %s" % c)


func test_by_night_the_moons_light_them() -> void:
	var night := {"horizon": Color.BLACK, "sun_colour": Color.WHITE, "sun_dir": Vector3.DOWN}
	_s.light(night, Vector3(0.2, 0.2, 0.3), Vector3.RIGHT)
	var m := _s.clouds.material_override as ShaderMaterial
	check((m.get_shader_parameter("sun_colour") as Color).b > 0.05, "some light")
	check_eq(m.get_shader_parameter("sun_dir"), Vector3.RIGHT, "from the moons")
