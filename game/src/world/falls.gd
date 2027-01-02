class_name Falls
extends Node3D
## Falling water where a stream goes down in steps (water.json "falls"): for
## each a sheet that leaps off the crest and, where the ground comes out to
## meet it, runs on over it down to the pool; foam where it lands and, near the
## camera, mist.

const SHADER := "res://shaders/falls.gdshader"
const SPRAY := "res://shaders/spray.gdshader"
const COLUMNS := 16
const ROWS := 28
## Speed of the water over the crest, m/s.
const LEAP_MS := 1.7
## A free fall leaps farther, in several sheets one behind the other: for each
## the share of the speed over the crest and how coarse its strands are.
const FREE_LEAP_MS := 2.6
const FREE_SHEETS: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(0.78, 0.6), Vector2(0.56, 1.3)]
## It hardly spreads on its way.
const FREE_SPREAD := 0.008
## It runs this high over the ground, and is followed this far at most, and
## as much farther as half its drop.
const OVER_M := 0.09
const RUN_M := 30.0
const STEP_M := 0.2
## Over the ground it spreads by this share of the way.
const SPREAD := 0.05
## The sheet begins this far before the crest and ends this deep in the pool.
const LEAD_M := 0.45
const SINK_M := 0.25
## A strand feels this far to its sides for the lower way, and how strongly it
## goes there.
const FEEL_M := 0.25
const ASIDE_MS2 := 9.0
## Farther than this it is not drawn, and farther than MIST_M without mist;
## high falls are seen FAR_SHARE and MIST_SHARE times their drop away.
const GONE_M := 420.0
const FAR_SHARE := 45.0
const MIST_SHARE := 14.0
## Up to this drop a fall has rock in its natural size; higher ones have it
## enlarged, so that they do not become a flat wall.
const NATURAL_DROP_M := 22.0
## Falling water does not get faster than this.
const TOP_MS := 24.0
## Falls are made this much before they come in sight.
const AHEAD_M := 120.0
const MIST_M := 75.0
const MIST_LOOK_S := 0.5
## Lower falls make no mist.
const MIST_DROP_M := 1.0
const GRAVITY := 9.8

## The mist of each fall that has any.
var mist: Array[CPUParticles3D] = []

var _wait := 0.0
var _rock: ShaderMaterial
var _waiting: Array[Dictionary] = []
var _making := {}
var _task := -1


## Adds the falls of `water` to `parent`; nothing without any.
static func add_to(parent: Node, water: Water, ground := Callable()) -> void:
	if water.falls.is_empty():
		return
	var out := Falls.new()
	out.name = "Falls"
	parent.add_child(out)
	out.build(water.falls, ground)


## Draws `falls`: [{at (engine position at the crest), dir, drop_m, width_m}].
## `ground`: height at engine x, z; unset, they fall freely. One with "free"
## does in any case: there is open space behind its water.
func build(falls: Array[Dictionary], ground := Callable()) -> void:
	_exit_tree()
	_waiting.clear()
	mist.clear()
	for child in get_children():
		child.free()
	for f in falls:
		var node := Node3D.new()
		node.position = f.at
		var dir: Vector2 = f.dir
		node.rotation.y = atan2(-dir.x, -dir.y)  # the water leaps towards its -Z
		add_child(node)
		var at := node.transform
		var work := {"node": node, "at": at, "wide": f.width_m, "drop": f.drop_m, "ground": ground}
		work.free = bool(f.get("free", false))
		if ground.is_valid():
			_waiting.append(work)
		else:
			_shape(work)
			_place(work)


## Makes the falls near `eye`, the nearest first, one at a time in the
## background: their rock takes a while to work out.
func make_near(eye: Vector3) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		finish()
	var next := -1
	var least := INF
	for i in _waiting.size():
		var away: float = eye.distance_to(_waiting[i].at.origin)
		if away > gone_m(_waiting[i].drop) + AHEAD_M:
			continue
		if away < least:
			least = away
			next = i
	if next >= 0:
		_making = _waiting.pop_at(next)
		_task = WorkerThreadPool.add_task(_shape.bind(_making), false, "a fall")


## Waits for the fall being made, if any, and shows it.
func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_place(_making)


## How far away a fall of this height is still drawn.
static func gone_m(drop_m: float) -> float:
	return maxf(GONE_M, drop_m * FAR_SHARE)


## How much larger than natural the rock and the strands of a fall are.
static func grain_of(drop_m: float) -> float:
	return clampf(drop_m / NATURAL_DROP_M, 1.0, 8.0)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Works out the rock and the water of one fall: adds "bed" (null without
## ground) with its "rock", the "sheets" and where the water "land"s.
static func _shape(work: Dictionary) -> void:
	var at: Transform3D = work.at
	var ground: Callable = work.ground
	var under := Callable()
	var columns := COLUMNS
	var rows := ROWS
	work.bed = null
	if work.free:
		_shape_free(work)
		return
	if ground.is_valid():
		var key := int(absf(at.origin.x) * 7.0 + absf(at.origin.z))
		var k := grain_of(work.drop)
		var bank := func(x: float, run: float) -> float:
			return _under(x * k, -run * k, at, ground) / k
		var bed := FallBed.new(work.wide / k, work.drop / k, key, bank, k)
		work.bed = bed
		work.rock = bed.mesh(k)
		under = _over_bed.bind(bed, k, at, ground)
		columns = clampi(roundi(work.wide * 4.0), 14, 44)
		rows = clampi(roundi(20.0 + work.drop * 7.0), ROWS, 200)
	var paths := paths_of(work.wide, work.drop, under, columns)
	var land := Vector3.ZERO
	for path in paths:
		land += path[-1] / paths.size()
	work.sheets = [sheet(paths, rows)]
	work.land = land


## The sheets of a fall with open space behind it.
static func _shape_free(work: Dictionary) -> void:
	work.sheets = []
	for s in FREE_SHEETS:
		var columns := clampi(roundi(work.wide * 0.5), 8, 44)
		var paths := paths_of(work.wide, work.drop, Callable(), columns, FREE_LEAP_MS * s.x)
		work.sheets.append(sheet(paths, clampi(roundi(work.drop * 0.5), ROWS, 160)))
		if work.sheets.size() == 1:
			work.land = paths[columns / 2][-1]


func _place(work: Dictionary) -> void:
	var node: Node3D = work.node
	var drop: float = work.drop
	var wide: float = work.wide
	if work.bed != null:
		_lay_bed(node, work.rock, drop)
	var speed := minf(sqrt(2.0 * GRAVITY * drop) + 1.0, TOP_MS)
	var gone := gone_m(drop)
	for i: int in work.sheets.size():
		var look := {"speed": speed, "grain": sqrt(grain_of(drop)), "shift": 37.0 * i}
		if work.free:
			look.grain *= FREE_SHEETS[i].y
			look.back = i > 0
			look.full = 1.0
		node.add_child(_shown(work.sheets[i], look, gone))
	var radius := foam_radius(wide, drop)
	var foam := _shown(_disc(radius), {"pool": true, "radius": radius}, gone)
	foam.position = Vector3(work.land.x, 0.04 - drop, work.land.z - 0.2)
	node.add_child(foam)
	if drop >= MIST_DROP_M:
		var spray := _mist(wide, drop)
		spray.position = foam.position + Vector3.UP * 0.2
		node.add_child(spray)
		spray.set_meta(&"far", maxf(MIST_M, drop * MIST_SHARE))
		mist.append(spray)


## The rock of a fall: seen, and solid to stand on.
func _lay_bed(node: Node3D, mesh: Mesh, drop_m: float) -> void:
	var one := MultiMesh.new()  # the look of large rocks reads its numbers from an instance
	one.transform_format = MultiMesh.TRANSFORM_3D
	one.use_custom_data = true
	one.mesh = mesh
	one.instance_count = 1
	one.set_instance_transform(0, Transform3D.IDENTITY)
	one.set_instance_custom_data(0, Color(0.75, 0.35, -drop_m, -drop_m - 4.0))
	var rock := MultiMeshInstance3D.new()
	rock.name = "Rock"
	rock.multimesh = one
	rock.material_override = _rock_look()
	rock.visibility_range_end = gone_m(drop_m)
	node.add_child(rock)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SolidShape.of(mesh)
	body.add_child(shape)
	node.add_child(body)


func _rock_look() -> ShaderMaterial:
	if _rock == null:
		_rock = RockKit.new().crag_material()
		_rock.set_shader_parameter("wet_by_colour", true)
	return _rock


## Height at x, z from the crest: the rock of the fall or the ground,
## whichever is higher.
static func _over_bed(
	x: float, z: float, bed: FallBed, k: float, at: Transform3D, ground: Callable
) -> float:
	return maxf(bed.height(x / k, -z / k) * k, _under(x, z, at, ground))


static func foam_radius(wide_m: float, drop_m: float) -> float:
	return wide_m * 0.55 + 0.5 * sqrt(drop_m)


## Height of the ground at a place given from the crest (transform `at`),
## over the crest.
static func _under(x: float, z: float, at: Transform3D, ground: Callable) -> float:
	var p := at * Vector3(x, 0.0, z)
	return float(ground.call(p.x, p.z)) - at.origin.y


## The way of the water in `columns` + 1 strands, crest at the origin, falling
## towards -Z: it leaps, and slides on wherever `under` (height at x, z) is in
## its way, aside from what stands in it, to SINK_M under the pool.
static func paths_of(
	wide_m: float, drop_m: float, under := Callable(), columns := COLUMNS, leap_ms := LEAP_MS
) -> Array[PackedVector3Array]:
	var spread := SPREAD if leap_ms == LEAP_MS else FREE_SPREAD
	var out: Array[PackedVector3Array] = []
	for c in columns + 1:
		var u := float(c) / columns
		var side := absf(u * 2.0 - 1.0)
		var x := (u - 0.5) * wide_m
		# a crest is never straight: here the water leaps further, there less
		var ragged := sin(u * 11.0) * 0.16 + sin(u * 23.0 + 1.7) * 0.1 - side * side * 0.3
		var speed := leap_ms * (1.0 + ragged)
		var path := PackedVector3Array([Vector3(x, 0.03, LEAD_M), Vector3(x, 0.03, 0.0)])
		var y := 0.03
		var fall_ms := 0.0
		var side_ms := 0.0
		var gone := 0.0
		while y > -drop_m - SINK_M and gone < RUN_M + drop_m * 0.5:
			gone += STEP_M
			var t := STEP_M / speed
			var free := y - fall_ms * t - 0.5 * GRAVITY * t * t
			fall_ms = minf(fall_ms + GRAVITY * t, TOP_MS)
			x += side_ms * t + (u - 0.5) * wide_m * spread * STEP_M
			if under.is_valid():
				var bed := float(under.call(x, -gone)) + OVER_M
				if bed > free:
					fall_ms = clampf((y - bed) / t, 0.0, fall_ms)
					free = bed
					var left := float(under.call(x - FEEL_M, -gone))
					var right := float(under.call(x + FEEL_M, -gone))
					side_ms += clampf((left - right) / FEEL_M, -1.5, 1.5) * ASIDE_MS2 * t
				side_ms *= 0.86
			y = free
			path.append(Vector3(x, maxf(y, -drop_m - SINK_M), -gone))
		out.append(path)
	if not under.is_valid():
		return out
	# At the sides the ground may keep the water from the pool: there it ends
	# where the middle has landed.
	var reach := -out[columns / 2][-1].z + 0.6
	for c in out.size():
		var n := out[c].size()
		while n > 4 and -out[c][n - 1].z > reach:
			n -= 1
		out[c].resize(n)
	return out


## For every point of `path` how wet it is (x: 0 where rock stands higher than
## the water has already sunk, so that it must pass beside it) and how hard it
## lands there (y: 0..1).
static func look_of(path: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var low := INF
	var hit := 0.0
	var steep := 0.0
	for i in path.size():
		low = minf(low, path[i].y)
		if i > 0:
			var now := (path[i - 1].y - path[i].y) / STEP_M
			hit = maxf(hit * 0.8, clampf((steep - now) * 0.45, 0.0, 1.0))
			steep = now
		out.append(Vector2(1.0 - smoothstep(0.05, 0.22, path[i].y - low), hit))
	return out


## The sheet along `paths`. COLOR.r: from the sides to the middle, COLOR.g:
## the share of the way down, COLOR.b and COLOR.a: see look_of.
static func sheet(paths: Array[PackedVector3Array], rows := ROWS) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lines: Array[PackedVector3Array] = []
	var looks: Array[PackedVector2Array] = []
	var lengths := PackedFloat32Array()
	for path in paths:
		var way := PackedFloat32Array([0.0])
		for i in range(1, path.size()):
			way.append(way[i - 1] + path[i - 1].distance_to(path[i]))
		var line := PackedVector3Array()
		var look := PackedVector2Array()
		var own := look_of(path)
		var i := 0
		for r in rows + 1:
			var at := way[-1] * r / rows
			while i < path.size() - 2 and way[i + 1] < at:
				i += 1
			var share := clampf((at - way[i]) / maxf(way[i + 1] - way[i], 1e-5), 0.0, 1.0)
			line.append(path[i].lerp(path[i + 1], share))
			look.append(own[i].lerp(own[i + 1], share))
		lines.append(line)
		looks.append(look)
		lengths.append(way[-1])
	var last := paths.size() - 1
	for r in rows + 1:
		for c in paths.size():
			var t := float(r) / rows
			var look := looks[c][r]
			st.set_color(Color(1.0 - absf(float(c) / last * 2.0 - 1.0), t, look.x, look.y))
			st.set_uv(Vector2(lines[c][0].x, t * lengths[c]))
			st.add_vertex(lines[c][r])
	for r in rows:
		for c in last:
			var k := r * paths.size() + c
			for i: int in [k, k + 1, k + last + 1, k + 1, k + last + 2, k + last + 1]:
				st.add_index(i)
	st.generate_normals()
	return st.commit()


static func _disc(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			st.set_color(Color.WHITE)
			st.set_uv(Vector2(x, z) * radius)
			st.add_vertex(Vector3(x, 0.0, z) * radius)
	for i: int in [0, 2, 1, 1, 2, 3]:
		st.add_index(i)
	return st.commit()


func _shown(mesh: Mesh, settings: Dictionary, gone: float) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	for key: String in settings:
		m.set_shader_parameter(key, settings[key])
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.material_override = m
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.visibility_range_end = gone
	return out


func _mist(wide_m: float, drop_m: float) -> CPUParticles3D:
	var look := ShaderMaterial.new()
	look.shader = load(SPRAY)
	var quad := QuadMesh.new()
	var low := minf(drop_m, 14.0)
	var tall := smoothstep(14.0, 150.0, drop_m)
	quad.size = Vector2.ONE * (0.7 + 0.25 * low + 22.0 * tall)
	quad.material = look
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.3, Color(1, 1, 1, lerpf(0.16, 0.09, tall)))
	var out := CPUParticles3D.new()
	out.mesh = quad
	out.amount = clampi(roundi(6.0 + drop_m * 4.0), 8, 32) + roundi(32.0 * tall)
	out.lifetime = 2.2 + 7.0 * tall
	out.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	out.emission_box_extents = Vector3(wide_m * 0.4, 0.1, 0.4 + 8.0 * tall)
	out.direction = Vector3(0.0, 1.0, -0.5)
	out.spread = 30.0
	out.gravity = Vector3(0.0, -0.12, 0.0)
	out.initial_velocity_min = 0.25
	out.initial_velocity_max = 0.5 + 0.2 * low + 3.0 * tall
	out.scale_amount_min = 0.6
	out.scale_amount_max = 1.4
	out.color_ramp = fade
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.emitting = false
	out.visible = false
	return out


func _process(delta: float) -> void:
	_wait -= delta
	var cam := get_viewport().get_camera_3d()
	if cam != null and (_task >= 0 or not _waiting.is_empty()):
		make_near(cam.global_position)
	if _wait > 0.0 or cam == null:
		return
	_wait = MIST_LOOK_S
	show_mist(cam.global_position)


## Mist only around `eye`.
func show_mist(eye: Vector3) -> void:
	for m in mist:
		var near := m.global_position.distance_to(eye) < float(m.get_meta(&"far", MIST_M))
		m.visible = near
		m.emitting = near
