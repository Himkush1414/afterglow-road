class_name Sleeve
extends RefCounted
## The mesh of a sleeve along a bone: a cloth tube from y = 0 (the elbow or
## the shoulder) to y = `length_m` (the wrist or the elbow), oval, with
## shallow folds that are darker inside. Both ends are round, so that the
## joints stay closed however far they bend; a hem goes around the far end.

const SIDES := 18
const RINGS := 18
## Rings of each round end.
const DOME := 5
## Width against depth of the arm's section.
const OVAL := 0.86
## The hem: how long (m), and how much wider than the sleeve.
const HEM_M := 0.022
const HEM := 1.09
## Darkest colour in a fold (1: as the cloth).
const FOLD_SHADE := 0.62


## A sleeve `length_m` long, `from_m` wide (radius) at its start and `to_m` at
## its end; folds are `fold_m` deep. The same `seed_no` gives the same folds.
static func build(
	length_m: float, from_m: float, to_m: float, fold_m: float, hem: bool, seed_no := 0
) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_no
	noise.frequency = 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := DOME + RINGS - 1
	for r in last + DOME + 1:
		var along := clampf(float(r - DOME) / (RINGS - 1), 0.0, 1.0)
		var radius := lerpf(from_m, to_m, along)
		var y := along * length_m
		if hem and y > length_m - HEM_M:
			radius *= HEM
		var full := radius
		if r < DOME or r > last:
			var bow := PI * 0.5 * float(DOME - r if r < DOME else r - last) / DOME
			radius *= maxf(cos(bow), 0.001)
			y += full * sin(bow) * (-1.0 if r < DOME else 1.0)
		for s in SIDES + 1:
			var a := TAU * float(s % SIDES) / SIDES
			var way := Vector3(cos(a), 0.0, sin(a) * OVAL)
			# folds lie across the arm, slanting, and smooth out at the hem
			var fold := noise.get_noise_3d(way.x * 1.2, along * 7.0 + way.z * 0.9, way.z * 1.2)
			fold = clampf(fold * 1.8, -1.0, 1.0) * (1.0 - smoothstep(0.85, 1.0, along))
			var shade := lerpf(1.0, FOLD_SHADE, clampf(-fold, 0.0, 1.0))
			if hem and r > last:
				shade *= 0.75  # inside the cuff
			st.set_color(Color(shade, shade, shade))
			st.set_uv(Vector2(float(s) / SIDES, along))
			st.add_vertex(way * (radius + fold * fold_m * radius / full) + Vector3(0.0, y, 0.0))
	var row := SIDES + 1
	for r in last + DOME:
		for s in SIDES:
			var i := r * row + s
			for k: int in [i, i + 1, i + row, i + 1, i + row + 1, i + row]:
				st.add_index(k)
	st.generate_normals()
	return st.commit()
