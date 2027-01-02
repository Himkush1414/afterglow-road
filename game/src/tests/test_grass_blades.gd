extends TestCase
## Plants built from triangles: tufts, fern fronds, flowers and seed spikes.

const TUFT := {
	"count": 8,
	"height_m": [0.2, 0.5],
	"width_m": 0.012,
	"spread_m": 0.1,
	"bend": 0.8,
	"colour": "#4F6B2C",
	"dry_colour": "#8A7B45"
}


func _with(more: Dictionary) -> Dictionary:
	var cfg := TUFT.duplicate()
	cfg.merge(more, true)
	return cfg


func _triangles(mesh: ArrayMesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func _count_kind(mesh: ArrayMesh, kind: float) -> int:
	var n := 0
	for c in mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray:
		n += int(absf(c.g - kind) < 0.1)
	return n


func test_blades_stay_in_their_height_and_stand_on_the_ground() -> void:
	var mesh := GrassBlades.mesh(TUFT, 5)
	check_eq(_triangles(mesh), 8 * 5, "five triangles a blade")
	var box := mesh.get_aabb()
	check_near(box.position.y, 0.0, 1e-4, "roots at 0")
	check(box.end.y <= 0.5 and box.end.y > 0.2, "height %.2f" % box.end.y)
	check_eq(_triangles(GrassBlades.mesh(TUFT, 5, 2)), 8 * 3, "less detail")


func test_same_seed_same_plant() -> void:
	var a := GrassBlades.mesh(TUFT, 5).surface_get_arrays(0)
	var b := GrassBlades.mesh(TUFT, 5).surface_get_arrays(0)
	var c := GrassBlades.mesh(TUFT, 6).surface_get_arrays(0)
	check_eq(a[Mesh.ARRAY_VERTEX], b[Mesh.ARRAY_VERTEX])
	check(a[Mesh.ARRAY_VERTEX] != c[Mesh.ARRAY_VERTEX], "another seed, another plant")


func test_a_frond_carries_leaflets_on_both_sides() -> void:
	var mesh := GrassBlades.mesh(_with({"count": 1, "leaflets": 6, "leaflet_m": 0.1}), 5)
	check_eq(_triangles(mesh), 3 + 6 * 2 * 2, "the midrib and two halves of each leaflet")
	check(mesh.get_aabb().size.length() < 1.5, "leaflets stay at the frond")


func test_heads_only_on_the_asked_blades() -> void:
	var flower := _with({"heads": 2, "petals": 5, "head_m": 0.02})
	var mesh := GrassBlades.mesh(flower, 5)
	var one := 5 * 4 + GrassBlades.CENTRE_SIDES
	var parts := _triangles(mesh) - 8 * 5
	check(parts == 2 * one or parts == one + 20 or parts == 40, "petals and centre: %d" % parts)
	check(_count_kind(mesh, GrassBlades.PETAL) > 0, "petals are marked")
	check(_count_kind(mesh, GrassBlades.CENTRE) > 0, "the centre is marked")
	var spike := GrassBlades.mesh(_with({"heads": 2, "petals": 0, "head_m": 0.05}), 5)
	check_eq(_triangles(spike), 8 * 5 + 2 * 4, "a spike is two crossed spindles")
	check_eq(_count_kind(spike, GrassBlades.CENTRE), 0, "no centre")


func test_blades_carry_their_offset_from_the_middle() -> void:
	var arrays := GrassBlades.mesh(_with({"count": 1, "bend": 0.0}), 5).surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var sum := Vector2.ZERO
	var widest := 0.0
	for i in uv.size():
		if colours[i].r == 0.0:
			sum += uv[i]
			widest = maxf(widest, uv[i].length())
		elif colours[i].r == 1.0:
			check_eq(uv[i], Vector2.ZERO, "a tip stays a point")
	check(sum.length() < 1e-5, "both sides alike: %s" % sum)
	check_near(widest, float(TUFT.width_m) * 0.5, 1e-4, "half the width at the root")


func test_a_club_stands_on_a_stem_as_thick_at_the_top() -> void:
	var cfg := _with(
		{"count": 1, "bend": 0.0, "heads": 1, "petals": 0, "head_m": 0.1, "head_width": 0.03}
	)
	var arrays := GrassBlades.mesh(cfg, 5).surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var foot: Array[float] = []
	var top: Array[float] = []
	for i in at.size():
		if colours[i].g == 0.0 and colours[i].r == 0.0:
			foot.append(at[i].x)
		elif colours[i].g == 0.0 and colours[i].r == 1.0:
			top.append(at[i].x)
	var wide: float = top.max() - top.min()
	check(wide > 0.008, "wide enough to see: %.4f" % wide)
	check(absf(wide - (foot.max() - foot.min())) < 1e-4, "as thick as at the foot")


func test_a_club_is_round_and_faces_outward() -> void:
	var cfg := _with(
		{"count": 1, "bend": 0.0, "heads": 1, "petals": 0, "head_m": 0.1, "head_width": 0.024}
	)
	var mesh := GrassBlades.mesh(cfg, 5)
	check_eq(
		_triangles(mesh),
		GrassBlades.CLUB_SIDES * 5 + 3 * GrassBlades.STEM_SIDES * 2,
		"two bands and a tip on a stem of three parts"
	)
	var arrays := mesh.surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var axis := Vector3.ZERO
	var n := 0
	for i in at.size():
		if colours[i].g > 0.9:
			axis += at[i]
			n += 1
	axis /= n
	for i in range(0, index.size(), 3):
		if colours[index[i]].g < 0.9:
			continue
		var a := at[index[i]]
		# The engine's front faces are wound clockwise.
		var face := (at[index[i + 2]] - a).cross(at[index[i + 1]] - a)
		check(face.dot(normals[index[i]]) > 0.0, "front side outward")
		var aside := Vector2(a.x - axis.x, a.z - axis.z).length()
		check(aside < 0.02, "no thicker than asked: %.3f" % aside)


func test_leaves_stand_on_the_stem_of_a_flower() -> void:
	var flower := {"count": 1, "heads": 1, "petals": 5, "head_m": 0.02}
	var bare := GrassBlades.mesh(_with(flower), 3)
	flower.merge({"stem_leaves": 4, "leaf_m": 0.12})
	var leafy := GrassBlades.mesh(_with(flower), 3)
	check_eq(_triangles(leafy) - _triangles(bare), 4 * 2)
	check(leafy.get_aabb().size.x > 0.08, "they reach out")


func test_a_bowl_has_broad_petals_that_rise_with_the_cup() -> void:
	var flower := {"count": 1, "heads": 1, "petals": 5, "head_m": 0.05, "cup": 0.0}
	var flat := GrassBlades.mesh(_with(flower), 3)
	check_eq(_count_kind(flat, GrassBlades.CENTRE) > 0, true)
	flower.cup = 1.0
	var bowl := GrassBlades.mesh(_with(flower), 3)
	check_eq(_triangles(bowl), _triangles(flat))
	check(
		bowl.get_aabb().end.y > flat.get_aabb().end.y + 0.02,
		"%.3f and %.3f m" % [bowl.get_aabb().end.y, flat.get_aabb().end.y]
	)


func test_a_spire_carries_its_bells_on_the_upper_stem() -> void:
	var cfg := _with({"count": 1, "heads": 1, "florets": 12, "head_m": 0.02, "spire_m": 0.2})
	var mesh := GrassBlades.mesh(cfg, 3)
	var arrays := mesh.surface_get_arrays(0)
	var points := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var colours := arrays[Mesh.ARRAY_COLOR] as PackedColorArray
	var low := INF
	var high := 0.0
	for i in points.size():
		if colours[i].g > 0.9:
			low = minf(low, points[i].y)
			high = maxf(high, points[i].y)
	check_near(high - low, 0.2, 0.06)
	check(low > 0.15, "the lowest bell at %.2f m" % low)


func test_the_plant_for_afar_is_lighter_and_as_tall() -> void:
	var kinds: Array[Dictionary] = [
		_with({"count": 18, "heads": 3, "petals": 0, "head_m": 0.07}),
		_with({"count": 11, "heads": 8, "petals": 5, "cup": 0.3, "head_m": 0.03}),
		_with({"count": 8, "heads": 5, "florets": 16, "head_m": 0.02, "spire_m": 0.3}),
		_with({"count": 9, "leaflets": 13, "leaflet_m": 0.2}),
	]
	for cfg in kinds:
		var near := GrassBlades.mesh(cfg, 3, 3)
		var far := GrassBlades.mesh(cfg, 3, 2, true)
		check(
			_triangles(far) < _triangles(near) * 0.6,
			"%d of %d triangles" % [_triangles(far), _triangles(near)]
		)
		check_near(far.get_aabb().end.y, near.get_aabb().end.y, 0.06)
		check_near(far.get_aabb().size.x, near.get_aabb().size.x, 0.25)


func test_a_ring_of_flowers_has_rolled_petals_and_long_threads() -> void:
	var ring := {"heads": 8, "umbel": 6, "petals": 6, "head_m": 0.08, "threads_m": 0.16}
	ring.merge({"head_colour": "#801018", "centre_colour": "#B5502E", "height_m": [0.4, 0.5]})
	var mesh := GrassBlades.mesh(_with(ring), 5)
	check(_count_kind(mesh, GrassBlades.PETAL) > 8 * 6 * 6 * 3, "petals and threads")
	check(_count_kind(mesh, GrassBlades.CENTRE) > 0, "something at the ends of the threads")
	var box := mesh.get_aabb()
	check(box.end.y > 0.5 and box.end.y < 0.8, "threads rise over the stems: %.2f" % box.end.y)
	check(box.position.y > -0.01, "nothing hangs to the ground")
	var far := GrassBlades.mesh(_with(ring), 5, 2, true)
	check(_triangles(far) < _triangles(mesh) * 0.35, "lighter from afar")
	check_near(far.get_aabb().size.x, box.size.x, 0.12, "and as large")
