extends TestCase
## Birds in the sky: count and mesh, staying around the viewer at their
## height, moving on with the viewer, hidden at night and in bad weather.

const CFG := {
	"flocks": 3,
	"per_flock": 5,
	"span_m": 1.5,
	"height_min_m": 40.0,
	"height_max_m": 60.0,
	"circle_m": 30.0,
	"range_m": 200.0,
	"spread_m": 6.0,
	"speed_mps": 10.0,
	"min_visibility_m": 2000.0,
}

var _b: Birds


func before_each() -> void:
	_b = Birds.new()
	tree.root.add_child(_b)
	check(_b.setup(CFG, 7), ", ".join(_b.errors))


func after_each() -> void:
	_b.free()


func _spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in _b.multimesh.instance_count:
		out.append(_b.place_of(i).origin)
	return out


func test_setup_needs_every_number() -> void:
	var less := CFG.duplicate()
	less.erase("span_m")
	check(not _b.setup(less), "refused")
	check_eq(_b.errors.size(), 1)


func test_the_mesh_is_small_and_as_wide_as_asked() -> void:
	var mesh := Birds.bird_mesh(1.5)
	check_near(mesh.get_aabb().size.x, 1.5, 1e-4, "wing span")
	check(mesh.surface_get_array_len(0) <= 48, "at most 16 triangles")


func test_flocks_circle_above_the_viewer_and_follow() -> void:
	var eye := Vector3(1000.0, 50.0, -400.0)
	_b.fly(0.1, eye, 0.5, 0.0)
	check(_b.visible, "by day")
	check_eq(_spots().size(), 15)
	var was := _spots()
	_b.fly(0.1, eye, 0.5, 0.0)
	var now := _spots()
	for i in was.size():
		var step := was[i].distance_to(now[i])
		check(step > 0.5 and step < 2.0, "bird %d flew %.2f m in 0.1 s" % [i, step])
	eye += Vector3(5000.0, 0.0, 0.0)
	_b.fly(0.1, eye, 0.5, 0.0)
	for p in _spots():
		var flat := Vector2(p.x - eye.x, p.z - eye.z).length()
		check(flat < 260.0, "around the viewer again (%.0f m)" % flat)
		check(p.y > eye.y + 30.0 and p.y < eye.y + 70.0, "at its height")
		check(_b.custom_aabb.has_point(p), "inside the drawn bounds")


func test_hidden_at_night_and_in_thick_weather() -> void:
	_b.fly(0.1, Vector3.ZERO, -0.1, 0.0)
	check(not _b.visible, "night")
	_b.fly(0.1, Vector3.ZERO, 0.5, 500.0)
	check(not _b.visible, "fog")
	_b.fly(0.1, Vector3.ZERO, 0.5, 8000.0)
	check(_b.visible, "clear again")
