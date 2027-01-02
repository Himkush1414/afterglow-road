class_name GrassBlades
extends RefCounted
## Builds small plants as triangles instead of pictures on cards: tufts of
## tapered blades that arch outward, fern fronds, and stems that carry a
## flower or a seed spike. Vertex colour, read by grass.gdshader: R how far
## up the blade (0 root, 1 tip), G what it is (0 green, CENTRE, PETAL),
## B a random number per blade. Numbers: the "blades" object of a
## ground-cover type.

## Vertex colour G of a flower's petals or a seed spike, and of its centre.
const PETAL := 1.0
const CENTRE := 0.5
## Half width of a seed spike as a share of its half length.
const SPIKE_WIDTH := 0.055
## A club: its sides, and the rings along it as (share of its length from the
## foot, share of its thickness).
const CLUB_SIDES := 5
const CLUB_RINGS: Array[Vector2] = [Vector2(0.0, 0.3), Vector2(0.06, 1.0), Vector2(0.92, 0.9)]
## Radius of the stem below a club as a share of the club's thickness.
const STEM_SHARE := 0.26
const STEM_SIDES := 3
## How far the leaflets of a frond face to their side.
const FROND_FOLD := 0.45
## A fern leaflet: half its width as a share of the way to the next pair, and
## how far its two halves are turned from each other.
const LEAFLET_WIDE := 0.5
const LEAFLET_FOLD := 0.3
## Points of a petal: how far to its side (of half its width), how far out and
## how light; the base, the two sides, the two shoulders and the tip.
const PETAL_SHAPE: Array[Vector3] = [
	Vector3(0.0, 0.08, 0.04),
	Vector3(-0.9, 0.55, 0.42),
	Vector3(0.9, 0.55, 0.42),
	Vector3(-0.72, 0.88, 0.74),
	Vector3(0.72, 0.88, 0.74),
	Vector3(0.0, 1.0, 0.9)
]
const CENTRE_SIDES := 6
## Flowers whose own number is above this are still buds.
const BUD_FROM := 0.86
## Where a petal of an umbel leaves its flower and where its tip looks: the
## angles to the flower's own direction.
const UMBEL_ROLL := Vector2(0.3, 3.9)
## Parts of such a petal.
const UMBEL_PARTS := 4
## Seen from afar: every how many-th blade is kept, how much wider it is, and
## how much larger the fewer bells of a spire and leaflets of a frond are.
const FAR_EVERY := 2
const FAR_WIDE := 1.9
const FAR_LARGE := 1.6
## Golden angle: spreads blades evenly round the plant.
const TURN := 2.39996


## The plant for `cfg`: `count` blades, height_m [low, high], width_m at the
## root, spread_m radius of the roots and bend (sideways share of the height
## at the tip). Optional: leaflets (pairs along each blade: a fern frond)
## with leaflet_m, the length of the longest, and leaf_width (its share of
## the length: broad leaves on a twig instead, with `berries` of radius
## berry_m on each); heads (blades that end in a
## flower) with petals (0: a seed spike) and head_m, its radius; a spike with
## a head_width is a round club of that thickness with a thin tip on top.
## cup (0..1) gives a flower broad petals that rise to a bowl; stem_leaves (a
## number) puts leaves of leaf_m on its stem; florets (a number) makes a spire
## of small bells round the upper spire_m of the stem; umbel (a number) puts that
## many flowers in a ring on top, each of `petals` narrow petals that roll
## back and as many threads of threads_m that bend upward.
## `segments`: parts a blade is bent in. The same `seed_value` gives the
## same plant. `far`: the same plant for a look from afar, with about a
## third of the triangles (twigs with broad leaves stay as they are).
static func mesh(cfg: Dictionary, seed_value: int, segments: int = 3, far := false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heights: Array = cfg.height_m
	var heads := int(cfg.get("heads", 0))
	var leaflets := int(cfg.get("leaflets", 0))
	var start := rng.randf() * TAU
	for i in int(cfg.count):
		var angle := start + i * TURN + rng.randf_range(-0.5, 0.5)
		var from_centre := sqrt(rng.randf())
		var root := Vector3(cos(angle), 0.0, sin(angle)) * from_centre * float(cfg.spread_m)
		var height := rng.randf_range(float(heights[0]), float(heights[1]))
		if i < heads:
			height = float(heights[1]) * rng.randf_range(0.62, 1.0)
		# Outer blades lean away from the middle, inner ones any way.
		var out_angle := angle + rng.randf_range(-1.0, 1.0) * (1.6 - from_centre)
		var out := Vector3(cos(out_angle), 0.0, sin(out_angle))
		var lean := height * float(cfg.bend) * rng.randf_range(0.35, 1.0)
		if i < heads:
			lean *= 0.4
		var side := out.cross(Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.7, 0.7))
		var blade := Blade.new(root, out * lean, height, side, rng.randf())
		if far and not cfg.has("leaf_width"):
			_far_blade(st, blade, cfg, i)
			continue
		if leaflets > 0:
			var longest := float(cfg.leaflet_m) * height / float(heights[1])
			if cfg.has("leaf_width"):
				_twig(st, blade, leaflets, longest, float(cfg.leaf_width), rng)
				for k in int(cfg.get("berries", 0)):
					_berry(st, blade, rng.randf_range(0.45, 0.98), float(cfg.berry_m), rng)
			else:
				_frond(st, blade, leaflets, longest)
		elif i < heads and cfg.has("head_width"):
			_stem(st, blade, float(cfg.head_width) * STEM_SHARE, segments)
		else:
			_strip(st, blade, float(cfg.width_m), segments)
		if i < heads:
			if cfg.has("head_width"):
				_club(st, blade, float(cfg.head_m), float(cfg.head_width) * 0.5)
			elif cfg.has("florets"):
				_spire(st, blade, int(cfg.florets), float(cfg.head_m), float(cfg.spire_m))
			elif cfg.has("umbel"):
				_umbel(st, blade, cfg, false)
			elif int(cfg.get("petals", 0)) > 0:
				_flower(st, blade, int(cfg.petals), float(cfg.head_m), float(cfg.get("cup", 0.0)))
			else:
				_spike(st, blade, float(cfg.head_m))
			for k in int(cfg.get("stem_leaves", 0)):
				_stem_leaf(st, blade, k, float(cfg.leaf_m))
	st.index()
	return st.commit()


## One blade: an arch from its root, bent more toward the tip.
class Blade:
	var root: Vector3
	var lean: Vector3
	var height: float
	var side: Vector3
	var shade: float

	func _init(from: Vector3, over: Vector3, up: float, across: Vector3, number: float) -> void:
		root = from
		lean = over
		height = up
		side = across
		shade = number

	func at(t: float) -> Vector3:
		# The tip of a blade that leans far sinks a little.
		var sink := lean.length() * 0.35 * t * t * t
		return root + lean * t * t + Vector3.UP * (height * t - sink)

	## Lit like the ground it grows from, a little toward where it leans.
	func normal() -> Vector3:
		return (Vector3.UP * height + lean * 0.6).normalized()


## `off`: how far `p` is from the middle line of its blade; the shader widens
## blades by it with distance.
static func _vertex(
	st: SurfaceTool, b: Blade, p: Vector3, t: float, kind := 0.0, off := Vector3.ZERO
) -> void:
	st.set_color(Color(t, kind, b.shade))
	st.set_normal(b.normal())
	st.set_uv(Vector2(off.x, off.z))
	st.add_vertex(p)


static func _strip(st: SurfaceTool, b: Blade, width: float, segments: int) -> void:
	var half := b.side * width * 0.5
	for k in segments:
		var t0 := float(k) / segments
		var t1 := float(k + 1) / segments
		var w0 := half * (1.0 - t0 * t0 * 0.8)
		var w1 := half * (1.0 - t1 * t1 * 0.8)
		_vertex(st, b, b.at(t0) - w0, t0, 0.0, -w0)
		_vertex(st, b, b.at(t0) + w0, t0, 0.0, w0)
		if k == segments - 1:
			_vertex(st, b, b.at(1.0), 1.0)
			continue
		_vertex(st, b, b.at(t1) + w1, t1, 0.0, w1)
		_vertex(st, b, b.at(t0) - w0, t0, 0.0, -w0)
		_vertex(st, b, b.at(t1) + w1, t1, 0.0, w1)
		_vertex(st, b, b.at(t1) - w1, t1, 0.0, -w1)


## Blade `i` of a plant seen from afar.
static func _far_blade(st: SurfaceTool, b: Blade, cfg: Dictionary, i: int) -> void:
	var leaflets := int(cfg.get("leaflets", 0))
	var width := float(cfg.width_m) * FAR_WIDE
	if leaflets > 0:
		var longest := float(cfg.leaflet_m) * b.height / float(cfg.height_m[1])
		_frond(st, b, ceili(leaflets * 0.5), longest * 1.2)
	elif i >= int(cfg.get("heads", 0)):
		if i % FAR_EVERY == 0:
			_strip(st, b, width, 1)
	else:
		_strip(st, b, width * 0.6, 1)
		var size := float(cfg.head_m)
		if cfg.has("head_width"):
			_club(st, b, size, float(cfg.head_width) * 0.5)
		elif cfg.has("florets"):
			var florets := ceili(int(cfg.florets) / 3.0)
			_spire(st, b, florets, size * FAR_LARGE, float(cfg.spire_m))
		elif cfg.has("umbel"):
			_umbel(st, b, cfg, true)
		elif int(cfg.get("petals", 0)) == 0:
			_spike(st, b, size)
		else:
			var u := b.side * size
			var v := (Vector3.UP + b.lean.normalized() * 0.5).cross(b.side).normalized() * size
			var top := b.at(1.0)
			for p: Vector3 in [u, v, -u, -u, -v, u]:
				_vertex(st, b, top + p, 1.0, PETAL)


## A round stem as thick at the top as below: a blade's tip is so thin that
## from a few metres the club on it would hang in the air.
static func _stem(st: SurfaceTool, b: Blade, radius: float, segments: int) -> void:
	for k in segments:
		var t0 := float(k) / segments
		var t1 := float(k + 1) / segments
		for s in STEM_SIDES:
			var u := b.side.rotated(Vector3.UP, TAU * s / STEM_SIDES) * radius
			var v := b.side.rotated(Vector3.UP, TAU * (s + 1) / STEM_SIDES) * radius
			var low := b.at(t0)
			var high := b.at(t1)
			for corner: Array in [[low, u], [high, u], [high, v], [low, u], [high, v], [low, v]]:
				var middle: Vector3 = corner[0]
				var off: Vector3 = corner[1]
				_vertex(st, b, middle + off, t1 if middle == high else t0, 0.0, off)


## Leaflets in pairs along the blade, longest a third of the way up. Those of
## one side face a little that way, so the two halves of a frond catch the
## light differently. A leaflet is a narrow lance: a point at the midrib, widest
## before the middle, a point at the tip, folded a little along its middle.
static func _frond(st: SurfaceTool, b: Blade, pairs: int, longest: float) -> void:
	_strip(st, b, longest * 0.05, 2)
	for k in pairs:
		var t := 0.14 + 0.84 * float(k) / pairs
		var length := longest * (minf(t / 0.35, 1.0) if t < 0.35 else 1.0 - 0.9 * (t - 0.35) / 0.65)
		var here := b.at(t)
		var step := b.at(minf(t + 0.8 / pairs, 1.0)) - here
		for s: float in [-1.0, 1.0]:
			var out := b.side * s * length - Vector3.UP * length * 0.18
			var tip := here + out + step * 0.75
			var normal := (b.normal() + b.side * s * FROND_FOLD).normalized()
			var along := step.normalized()
			# each leaflet a little its own shade
			var shade := clampf(
				b.shade + 0.35 * (fposmod(k * 0.618 + s * 0.23, 1.0) - 0.5), 0.0, 1.0
			)
			var wide := here + out * 0.36 + step * 0.25
			for half: float in [-1.0, 1.0]:
				var points: Array[Vector3] = [here, wide + step * half * LEAFLET_WIDE, tip]
				for p in points:
					st.set_color(Color(minf(t + 0.1, 1.0) if p == tip else t, 0.0, shade))
					st.set_normal((normal + along * half * LEAFLET_FOLD).normalized())
					st.set_uv(Vector2.ZERO)
					st.add_vertex(p)


## A thin stem with `pairs` pairs of broad leaves, each folded along its
## middle and turned a little its own way.
static func _twig(
	st: SurfaceTool, b: Blade, pairs: int, longest: float, wide: float, rng: RandomNumberGenerator
) -> void:
	_strip(st, b, longest * 0.05, 2)
	for k in pairs:
		var t := 0.25 + 0.75 * float(k + 1) / pairs
		var here := b.at(t)
		var along := (here - b.at(t - 0.1)).normalized()
		var length := longest * rng.randf_range(0.65, 1.0) * (1.15 - 0.45 * t)
		for s: float in [-1.0, 1.0]:
			var out := (b.side * s + along * rng.randf_range(0.2, 0.7)).rotated(
				along, rng.randf_range(-0.9, 0.9)
			)
			out = (out.normalized() - Vector3.UP * 0.12).normalized() * length
			var across := out.cross(Vector3.UP).normalized() * length * wide * 0.5
			var fold := here + out * 0.45 + Vector3.UP * length * 0.05
			var tip := here + out - Vector3.UP * length * 0.12
			for p: Vector3 in [here, fold - across, tip, here, tip, fold + across]:
				_vertex(st, b, p, t)


## A round berry that hangs beside the twig at `t`.
static func _berry(
	st: SurfaceTool, b: Blade, t: float, radius: float, rng: RandomNumberGenerator
) -> void:
	var aside := Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
	var at := b.at(t) + aside * radius * 2.5 - Vector3.UP * radius
	for k in 4:
		var u := aside.rotated(Vector3.UP, k * PI * 0.5) * radius
		var v := aside.rotated(Vector3.UP, (k + 1) * PI * 0.5) * radius
		for end: Vector3 in [Vector3.UP * radius, Vector3.DOWN * radius]:
			for p: Vector3 in [end, u, v]:
				_vertex(st, b, at + p, t, PETAL)


## A round seed club, 2 x `half` long, that sits on the end of its stem and
## closes in a thin tip.
static func _club(st: SurfaceTool, b: Blade, half: float, radius: float) -> void:
	var along := (b.at(1.0) - b.at(0.8)).normalized()
	var foot := b.at(1.0) - along * half
	var u := b.side.slide(along).normalized()
	var tip := foot + along * half * 2.6
	for k in CLUB_SIDES:
		var a := u.rotated(along, TAU * k / CLUB_SIDES)
		var c := u.rotated(along, TAU * (k + 1) / CLUB_SIDES)
		for r in CLUB_RINGS.size():
			var here := foot + along * CLUB_RINGS[r].x * half * 2.0
			var wide := CLUB_RINGS[r].y * radius
			if r == CLUB_RINGS.size() - 1:
				_club_triangle(st, b, [here + a * wide, tip, here + c * wide], [a, along, c])
				continue
			var next := foot + along * CLUB_RINGS[r + 1].x * half * 2.0
			var wide_next := CLUB_RINGS[r + 1].y * radius
			var low := [here + a * wide, here + c * wide]
			var high := [next + a * wide_next, next + c * wide_next]
			_club_triangle(st, b, [low[0], high[0], high[1]], [a, a, c])
			_club_triangle(st, b, [low[0], high[1], low[1]], [a, c, c])


static func _club_triangle(st: SurfaceTool, b: Blade, points: Array, normals: Array) -> void:
	for i in 3:
		st.set_color(Color(1.0, PETAL, b.shade))
		st.set_normal(normals[i])
		st.set_uv(Vector2.ZERO)
		st.add_vertex(points[i])


## A seed spike: two crossed spindles, widest below the middle.
static func _spike(st: SurfaceTool, b: Blade, radius: float) -> void:
	var top := b.at(1.0)
	var along := (top - b.at(0.8)).normalized()
	var low := top - along * radius
	var belly := top - along * radius * 0.3
	var high := top + along * radius
	for turn: float in [0.0, PI * 0.5]:
		var across := b.side.rotated(Vector3.UP, turn) * radius * SPIKE_WIDTH
		for p: Vector3 in [low, belly + across, high, low, high, belly - across]:
			_vertex(st, b, p, 1.0, PETAL)


## A flower of `petals` curved petals, flat at `cup` 0 and a bowl at 1. Each
## is a little larger or smaller, looks its own way, and some are still buds.
static func _flower(st: SurfaceTool, b: Blade, petals: int, radius: float, cup: float) -> void:
	var own := fposmod(b.shade * 7.31, 1.0)
	var bud := own > BUD_FROM
	var size := radius * (0.55 if bud else lerpf(0.75, 1.15, fposmod(own * 5.3, 1.0)))
	var rise := 1.7 if bud else cup + 0.12 * own
	var top := b.at(1.0)
	var turned := b.side * (fposmod(own * 3.7, 1.0) - 0.5) * 1.1
	var face := (Vector3.UP + b.lean.normalized() * 0.45 + turned).normalized()
	var u := face.cross(Vector3(0.31, 0.2, 0.93)).normalized()
	var v := face.cross(u)
	var half := PI / petals * (1.12 if petals < 8 else 0.92)  # broad ones lie over each other
	for k in petals:
		var mid := TAU * (k + 0.12 * sin(k * 2.4 + own * 9.0)) / petals
		var long := size * (0.92 + 0.12 * sin(k * 4.1 + own * 20.0))
		var points: Array[Vector3] = []
		for q: Vector3 in PETAL_SHAPE:
			var a := mid + half * q.x
			var up := rise * q.y * q.y * 0.85 + 0.05 * (k % 2) - 0.16 * (1.0 - cup) * pow(q.y, 4.0)
			var out := q.y / sqrt(1.0 + rise * rise * 0.8)
			points.append(top + ((u * cos(a) + v * sin(a)) * out + face * up) * long)
		var away := u * cos(mid) + v * sin(mid)
		var lit := (face - away * rise * 0.55 + away * 0.25 + b.normal() * 0.35).normalized()
		var tone := 0.12 * sin(k * 2.9 + own * 11.0)
		for i: int in [0, 1, 2, 1, 3, 4, 1, 4, 2, 3, 5, 4]:
			st.set_color(Color(1.0, PETAL, clampf(PETAL_SHAPE[i].z + tone, 0.0, 1.0)))
			var fold := (u * -sin(mid) + v * cos(mid)) * PETAL_SHAPE[i].x * 0.3
			st.set_normal((lit + fold).normalized())
			st.set_uv(Vector2.ZERO)
			st.add_vertex(points[i])
	if bud:
		return
	var heart := size * (0.2 if petals < 8 else 0.3)
	for k in CENTRE_SIDES:
		_vertex(st, b, top + face * heart * 0.8, 1.0, CENTRE)
		for n in 2:
			var a := TAU * (k + n) / CENTRE_SIDES
			_vertex(
				st, b, top + (u * cos(a) + v * sin(a)) * heart + face * heart * 0.2, 1.0, CENTRE
			)


## A ring of cfg.umbel flowers that look outward from the top of the stem. Each
## petal is a narrow band that leaves the flower forward and rolls back on
## itself; the threads between them rise in a bow. `far`: with about a fifth
## of the triangles.
static func _umbel(st: SurfaceTool, b: Blade, cfg: Dictionary, far: bool) -> void:
	var flowers := int(cfg.umbel)
	var petals := int(cfg.petals)
	var top := b.at(1.0)
	for f in flowers:
		var own := fposmod(b.shade * 9.7 + f * 0.618, 1.0)
		var size := float(cfg.head_m) * lerpf(0.85, 1.12, own)
		var aside := b.side.rotated(Vector3.UP, TAU * (f + 0.35 * own) / flowers)
		var face := (aside + Vector3.UP * lerpf(0.15, 0.5, own)).normalized()
		var heart := top + face * size * 0.55
		var u := face.cross(Vector3.UP).normalized()
		var v := u.cross(face)
		_band(st, b, [top, heart], [u, u], [size * 0.05, size * 0.06], [0.0, 0.0], 0.0)
		for k in petals:
			var a := TAU * (k + 0.2 * sin(k * 2.4 + own * 9.0)) / petals
			var away := u * cos(a) + v * sin(a)
			var across := v * cos(a) - u * sin(a)
			if far:
				var bow := heart + (face * 0.45 + away * 0.7) * size
				var tip := heart + (away * 1.1 - face * 0.3) * size
				var half := across * size * 0.11
				for p: Vector3 in [heart, bow - half, bow + half, bow - half, tip, bow + half]:
					_vertex(st, b, p, 1.0, PETAL)
				if k % 2 == 0:
					var end := heart + (face * 0.9 + Vector3.UP * 0.5) * float(cfg.threads_m)
					for p: Vector3 in [heart - half * 0.15, end, heart + half * 0.15]:
						_vertex(st, b, p, 1.0, PETAL)
				continue
			var spine := [heart]
			var sides := [across]
			var wide := [size * 0.05]
			var light := [0.1]
			for q in UMBEL_PARTS:
				var t := (q + 1.0) / UMBEL_PARTS
				var roll := lerpf(UMBEL_ROLL.x, UMBEL_ROLL.y, (q + 0.5) / UMBEL_PARTS)
				var step := face * cos(roll) + away * sin(roll)
				spine.append(spine[q] + step * size * 1.7 / UMBEL_PARTS)
				# a little wavy along its edge
				sides.append(across + away * 0.5 * sin(q * 2.2 + k + own * 6.0))
				wide.append(size * 0.085 * (1.0 - pow(absf(t - 0.45) * 1.8, 2.5)) + 0.0006)
				light.append(lerpf(0.15, 0.75, sin(t * PI)) + 0.15 * (k % 2))
			_band(st, b, spine, sides, wide, light, PETAL)
			var go := (face + away.rotated(face, PI / petals) * 0.3).normalized()
			var long := float(cfg.threads_m) * lerpf(0.85, 1.1, fposmod(own + k * 0.37, 1.0))
			var bend := heart + go * long * 0.5
			go = (go + Vector3.UP * 0.8).normalized()
			var end := bend + go * long * 0.5
			var thin := size * 0.018
			_band(st, b, [heart, bend, end], [u, u, u], [thin, thin, thin], [0.6, 0.7, 0.9], PETAL)
			for p: Vector3 in [
				end - u * size * 0.05, end + go * size * 0.16, end + u * size * 0.05
			]:
				_vertex(st, b, p, 1.0, CENTRE)


## A band through `spine`, half as wide as `wide` to each of `sides`, with the
## brightness `light` along it.
static func _band(
	st: SurfaceTool, b: Blade, spine: Array, sides: Array, wide: Array, light: Array, kind: float
) -> void:
	for q in spine.size() - 1:
		var w0: Vector3 = sides[q] * wide[q]
		var w1: Vector3 = sides[q + 1] * wide[q + 1]
		var along: Vector3 = spine[q + 1] - spine[q]
		var normal := along.cross(w0 + w1).normalized()
		if normal.y < 0.0:
			normal = -normal
		for corner: Array in [[q, -w0], [q, w0], [q + 1, w1], [q, -w0], [q + 1, w1], [q + 1, -w1]]:
			var i: int = corner[0]
			st.set_color(Color(1.0, kind, light[i] if kind > 0.0 else b.shade))
			st.set_normal((normal + b.normal()).normalized())
			st.set_uv(Vector2.ZERO)
			st.add_vertex(spine[i] + corner[1])


## A narrow leaf that stands off the stem and bends down.
static func _stem_leaf(st: SurfaceTool, b: Blade, k: int, long: float) -> void:
	var t := 0.12 + 0.62 * fposmod(k * 0.382 + b.shade, 1.0)
	var out := b.side.rotated(Vector3.UP, k * TURN + b.shade * TAU)
	var length := long * (1.15 - t * 0.8)
	var here := b.at(t)
	var wide := out.cross(Vector3.UP) * length * 0.085
	var belly := here + out * length * 0.4 + Vector3.UP * length * 0.42
	var tip := here + out * length * 0.85 + Vector3.UP * length * 0.55
	for p: Vector3 in [here, belly - wide, tip, here, tip, belly + wide]:
		_vertex(st, b, p, minf(t + 0.1, 1.0))


## Small bells round the upper `length` of the stem, smaller toward the tip.
static func _spire(st: SurfaceTool, b: Blade, florets: int, radius: float, length: float) -> void:
	var from := clampf(1.0 - length / maxf(b.height, 0.001), 0.0, 0.95)
	for k in florets:
		var up := (k + 0.5) / florets
		var t := lerpf(from, 1.0, up)
		var at := b.at(t)
		var out := b.side.rotated(Vector3.UP, k * TURN)
		var across := out.cross(Vector3.UP)
		var size := radius * (1.0 - 0.65 * up)
		var mouth := at + out * size * 1.5 - Vector3.UP * size * 0.35
		for p: Vector3 in [
			at + Vector3.UP * size * 0.7,
			mouth + across * size * 0.8,
			mouth - across * size * 0.8,
			at - Vector3.UP * size * 0.5,
			mouth - across * size * 0.8,
			mouth + across * size * 0.8,
		]:
			_vertex(st, b, p, t, PETAL)
