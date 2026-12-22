class_name GrassBlades
extends RefCounted
## Builds a tuft of real grass: thin tapered blades that bend outward, as
## triangles instead of a picture on a card. Vertex colour R is the tip
## weight that grass.gdshader leans by. Numbers: the "blades" object of a
## ground-cover type.

## Triangles per blade: a quad below and a pointed triangle above.
const BLADE_TRIANGLES := 3
## Height share of the bend between the two parts of a blade.
const KNEE := 0.55


## The tuft for `cfg`: count blades, height_m [low, high], width_m at the
## root, spread_m radius of the roots and bend (sideways share of the height
## at the tip). The same `seed_value` gives the same tuft.
static func mesh(cfg: Dictionary, seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heights: Array = cfg.height_m
	for i in int(cfg.count):
		var angle := rng.randf() * TAU
		var root := Vector3(cos(angle), 0.0, sin(angle)) * sqrt(rng.randf()) * float(cfg.spread_m)
		var height := rng.randf_range(float(heights[0]), float(heights[1]))
		var out := Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		var lean := out * height * float(cfg.bend) * rng.randf_range(0.4, 1.0)
		var side := out.rotated(Vector3.UP, rng.randf_range(0.6, 2.5)) * float(cfg.width_m) * 0.5
		var knee := root + lean * KNEE * KNEE + Vector3.UP * height * KNEE
		var tip := root + lean + Vector3.UP * height
		# Lit like the ground it grows from, a little toward where it leans.
		var normal := (Vector3.UP + out * 0.35).normalized()
		var points := [
			[root - side, 0.0],
			[root + side, 0.0],
			[knee + side * 0.8, KNEE],
			[root - side, 0.0],
			[knee + side * 0.8, KNEE],
			[knee - side * 0.8, KNEE],
			[knee - side * 0.8, KNEE],
			[knee + side * 0.8, KNEE],
			[tip, 1.0],
		]
		for p: Array in points:
			st.set_color(Color(p[1], 0.0, 0.0))
			st.set_normal(normal)
			st.set_uv(Vector2(0.5, 1.0 - float(p[1])))
			st.add_vertex(p[0])
	st.index()
	return st.commit()
