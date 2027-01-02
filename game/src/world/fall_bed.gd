class_name FallBed
extends RefCounted
## The rock a fall runs down, made up from its width, its drop and a seed:
## broken ledges one below the other, each with blocks standing out or set
## back, loose boulders on the crest, on the treads and in the pool, and
## shoulders that hold the water at both sides and break up into boulders in
## the banks. Heights are metres over the
## crest at `x` to the right and `run` metres on, the way the water goes.

const GRID_X := 0.3
const GRID_RUN := 0.22
## The rock starts this far before the crest, below the water.
const LEAD_M := 2.0
const TAIL_M := 3.4
## How far it reaches beyond the water at each side.
const SIDE_M := 6.0
## The shoulders themselves are gone this far beside the water, more or less.
const SHOULDER_M := 2.4
const COVER_M := 0.2
const POOL_M := 0.55

var wide_m := 0.0
var drop_m := 0.0
## Metres from the crest to the foot of the last ledge.
var run_m := 0.0
var columns := 0
var rows := 0

var _ledges: Array[Vector4] = []  # run, height, width of a block, key
var _boulders: Array[Vector4] = []  # x, run, radius, foot
var _noise := FastNoiseLite.new()
var _heights := PackedFloat32Array()


## `bank` gives the height of the ground over the crest at (x, run). `grain`:
## how much enlarged this rock will be shown; the more, the fewer boulders stand
## in the water, or a high fall looks full of holes.
func _init(wide: float, drop: float, seed_value: int, bank := Callable(), grain := 1.0) -> void:
	wide_m = wide
	drop_m = drop
	_noise.seed = seed_value
	_noise.frequency = 0.45
	_noise.fractal_octaves = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := clampi(roundi(drop / rng.randf_range(1.1, 1.7)), 1, 9)
	var shares: Array[float] = []
	var total := 0.0
	for i in count:
		shares.append(rng.randf_range(0.5, 1.5))
		total += shares[i]
	var at := 0.0
	for i in count:
		var high := drop * shares[i] / total
		_ledges.append(Vector4(at, high, rng.randf_range(0.7, 1.5), rng.randf() * 100.0))
		at += rng.randf_range(0.3, 0.8) + high * rng.randf_range(0.15, 0.45)
	run_m = at
	_lay_boulders(rng, 1.0 / maxf(grain, 1.0))
	if bank.is_valid():
		_lay_banks(rng, bank)
	_fill()


func _lay_boulders(rng: RandomNumberGenerator, share: float) -> void:
	var big := clampf(0.32 + drop_m * 0.07, 0.35, 1.0)
	var half := wide_m * 0.5
	for i in maxi(1, roundi(wide_m * 0.35 * share)):  # they part the water at the crest
		var r := big * rng.randf_range(0.5, 0.9)
		_boulder(rng.randf_range(-half, half) * 0.9, rng.randf_range(-0.5, 0.15), r)
	for ledge in _ledges:
		for i in maxi(1 if share >= 1.0 else 0, roundi(wide_m * 0.3 * share)):
			var r := big * rng.randf_range(0.5, 1.15)
			_boulder(rng.randf_range(-half, half), ledge.x + 0.45 + r * 0.5, r)
	for i in maxi(2, roundi(wide_m * 0.6)):  # in the pool
		var r := big * rng.randf_range(0.45, 1.1)
		_boulder(rng.randf_range(-half, half) * 1.15, run_m + rng.randf_range(0.3, 2.4), r)


## Boulders half sunk into the ground beside the fall, the large ones close
## to it.
func _lay_banks(rng: RandomNumberGenerator, bank: Callable) -> void:
	for side: float in [-1.0, 1.0]:
		for i in 5 + roundi(drop_m * 1.3):
			var off := rng.randf()
			var x := side * (wide_m * 0.5 + 1.7 + off * off * (SIDE_M - 2.8))
			var run := rng.randf_range(-LEAD_M + 0.6, run_m + TAIL_M - 0.8)
			var r := lerpf(1.45, 0.5, off) * rng.randf_range(0.6, 1.0)
			_boulders.append(Vector4(x, run, r, float(bank.call(x, run)) - r * 0.3))


func _boulder(x: float, run: float, r: float) -> void:
	_boulders.append(Vector4(x, run, r, _ledge_height(x, run) + r * 0.1))


## Steps from -1 to 1 along a ledge: blocks of rock with narrow joints.
func _block(x: float, wide: float, key: float) -> float:
	var at := x / wide + key
	var cell := floorf(at)
	var here := _hash(cell + key)
	var share := smoothstep(0.86, 1.0, at - cell)
	return lerpf(here, _hash(cell + 1.0 + key), share) * 2.0 - 1.0


static func _hash(n: float) -> float:
	return fposmod(sin(n * 127.1) * 43758.5453, 1.0)


func _ledge_height(x: float, run: float) -> float:
	var y := -COVER_M
	for ledge in _ledges:
		var lip := ledge.x + _block(x, ledge.z, ledge.w) * 0.28
		var low := _block(x, ledge.z * 0.7, ledge.w + 31.0) * 0.1
		y -= (ledge.y + low) * smoothstep(-0.04, 0.26, run - lip)
	return y


## Height of the rock over the crest.
func rock_at(x: float, run: float) -> float:
	var y := _ledge_height(x, run)
	y += _noise.get_noise_3d(x, run, y * 0.8) * 0.3
	y -= maxf(run - run_m, 0.0) * 0.35 + POOL_M * smoothstep(run_m - 0.2, run_m + 0.5, run)
	var out := absf(x) - wide_m * 0.5
	if out > -0.4:  # a shoulder, then down into the bank
		y += smoothstep(-0.4, 0.9, out) * (0.55 + 0.25 * _block(run, 1.1, 7.0))
		var ends := 0.75 + 0.35 * _block(run, 1.7, 23.0)
		y -= smoothstep(0.7 * ends, SHOULDER_M * ends, out) * (3.5 + drop_m)
	for b in _boulders:
		var d := (Vector2(x, run) - Vector2(b.x, b.y)).length_squared() / (b.z * b.z)
		if d < 1.0:
			y = maxf(
				y, b.w + b.z * 0.85 * sqrt(1.0 - d) + _noise.get_noise_2d(x * 3.0, run * 3.0) * 0.12
			)
	return y


func _fill() -> void:
	columns = ceili((wide_m + SIDE_M * 2.0) / GRID_X) + 1
	rows = ceili((LEAD_M + run_m + TAIL_M) / GRID_RUN) + 1
	_heights.resize(columns * rows)
	for j in rows:
		for i in columns:
			_heights[j * columns + i] = rock_at(_x(i), j * GRID_RUN - LEAD_M)


func _x(i: int) -> float:
	return (float(i) / (columns - 1) - 0.5) * (wide_m + SIDE_M * 2.0)


## The same from the grid of the mesh; far below outside of it.
func height(x: float, run: float) -> float:
	var u := (x / (wide_m + SIDE_M * 2.0) + 0.5) * (columns - 1)
	var v := (run + LEAD_M) / GRID_RUN
	if u < 0.0 or v < 0.0 or u >= columns - 1 or v >= rows - 1:
		return -INF
	var i := int(u)
	var j := int(v)
	var k := j * columns + i
	var near := lerpf(_heights[k], _heights[k + 1], u - i)
	var far := lerpf(_heights[k + columns], _heights[k + columns + 1], u - i)
	return lerpf(near, far, v - j)


## The rock as a mesh, rounded by running water, crest at the origin, falling to -Z,
## `size` times as large as it was worked out.
func mesh(size := 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for j in rows - 1:
		for i in columns - 1:
			var a := _point(i, j)
			var b := _point(i + 1, j)
			var c := _point(i, j + 1)
			var d := _point(i + 1, j + 1)
			for p: Vector3 in [a, c, b, b, c, d]:
				st.set_color(Color(wet_at(p.x), 0.0, 0.0))
				st.add_vertex(p * size)
	st.generate_normals()
	return st.commit()


## How wet the rock is there: under the water and splashed beside it.
func wet_at(x: float) -> float:
	return 1.0 - smoothstep(-0.1, 0.9, absf(x) - wide_m * 0.5)


func _point(i: int, j: int) -> Vector3:
	return Vector3(_x(i), _heights[j * columns + i], LEAD_M - j * GRID_RUN)
