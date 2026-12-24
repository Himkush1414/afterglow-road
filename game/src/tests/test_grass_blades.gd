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
	check_eq(_triangles(mesh), 3 + 6 * 2)
	check(mesh.get_aabb().size.length() < 1.5, "leaflets stay at the frond")


func test_heads_only_on_the_asked_blades() -> void:
	var flower := _with({"heads": 2, "petals": 5, "head_m": 0.02})
	var mesh := GrassBlades.mesh(flower, 5)
	check_eq(_triangles(mesh), 8 * 5 + 2 * 5 * 2, "petals and centre")
	check(_count_kind(mesh, GrassBlades.PETAL) > 0, "petals are marked")
	check(_count_kind(mesh, GrassBlades.CENTRE) > 0, "the centre is marked")
	var spike := GrassBlades.mesh(_with({"heads": 2, "petals": 0, "head_m": 0.05}), 5)
	check_eq(_triangles(spike), 8 * 5 + 2 * 4, "a spike is two crossed spindles")
	check_eq(_count_kind(spike, GrassBlades.CENTRE), 0, "no centre")


func test_a_club_is_round_and_faces_outward() -> void:
	var cfg := _with(
		{"count": 1, "bend": 0.0, "heads": 1, "petals": 0, "head_m": 0.1, "head_width": 0.024}
	)
	var plain := _triangles(GrassBlades.mesh(_with({"count": 1, "bend": 0.0}), 5))
	var mesh := GrassBlades.mesh(cfg, 5)
	check_eq(
		_triangles(mesh) - plain,
		GrassBlades.CLUB_SIDES * 5 + 5,
		"two bands, a tip, a second stem strip"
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
