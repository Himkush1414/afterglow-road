class_name Falls
extends Node3D
## Falling water where a stream goes down in steps (water.json "falls"): for
## each a sheet that leaps off the crest and, where the ground comes out to
## meet it, runs on over it down to the pool; foam where it lands and, near the
## camera, mist.

const SHADER := "res://shaders/falls.gdshader"
const COLUMNS := 16
const ROWS := 28
## Speed of the water over the crest, m/s.
const LEAP_MS := 1.7
## It runs this high over the ground, and is followed this far at most.
const OVER_M := 0.09
const RUN_M := 30.0
const STEP_M := 0.2
## Over the ground it spreads by this share of the way.
const SPREAD := 0.05
## The sheet begins this far before the crest and ends this deep in the pool.
const LEAD_M := 0.45
const SINK_M := 0.25
## Farther than this it is not drawn, and farther than MIST_M without mist.
const GONE_M := 420.0
const MIST_M := 75.0
const MIST_LOOK_S := 0.5
## Lower falls make no mist.
const MIST_DROP_M := 1.0
const GRAVITY := 9.8

## The mist of each fall that has any.
var mist: Array[CPUParticles3D] = []

var _wait := 0.0


## Adds the falls of `water` to `parent`; nothing without any.
static func add_to(parent: Node, water: Water, ground := Callable()) -> void:
	if water.falls.is_empty():
		return
	var out := Falls.new()
	out.name = "Falls"
	parent.add_child(out)
	out.build(water.falls, ground)


## Draws `falls`: [{at (engine position at the crest), dir, drop_m, width_m}].
## `ground`: height at engine x, z; unset, they fall freely.
func build(falls: Array[Dictionary], ground := Callable()) -> void:
	mist.clear()
	for child in get_children():
		child.free()
	for f in falls:
		var node := Node3D.new()
		node.position = f.at
		var dir: Vector2 = f.dir
		node.rotation.y = atan2(-dir.x, -dir.y)  # the water leaps towards its -Z
		add_child(node)
		var drop: float = f.drop_m
		var wide: float = f.width_m
		var under := Callable()
		if ground.is_valid():
			under = _under.bind(node.transform, ground)
		var paths := paths_of(wide, drop, under)
		var land := Vector3.ZERO
		for path in paths:
			land += path[-1] / paths.size()
		node.add_child(_shown(sheet(paths), {"speed": sqrt(2.0 * GRAVITY * drop) + 1.0}))
		var foam := _shown(_disc(foam_radius(wide, drop)), {"pool": true})
		(foam.material_override as ShaderMaterial).set_shader_parameter(
			"radius", foam_radius(wide, drop)
		)
		foam.position = Vector3(land.x, 0.04 - drop, land.z - 0.2)
		node.add_child(foam)
		if drop >= MIST_DROP_M:
			var spray := _mist(wide, drop)
			spray.position = foam.position + Vector3.UP * 0.2
			node.add_child(spray)
			mist.append(spray)


static func foam_radius(wide_m: float, drop_m: float) -> float:
	return wide_m * 0.55 + 0.5 * sqrt(drop_m)


## Height of the ground at a place given from the crest (transform `at`),
## over the crest.
static func _under(x: float, z: float, at: Transform3D, ground: Callable) -> float:
	var p := at * Vector3(x, 0.0, z)
	return float(ground.call(p.x, p.z)) - at.origin.y


## The way of the water in COLUMNS + 1 strands, crest at the origin, falling
## towards -Z: it leaps, and slides on wherever `under` (height at x, z) is in
## its way, to SINK_M under the pool.
static func paths_of(
	wide_m: float, drop_m: float, under := Callable()
) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for c in COLUMNS + 1:
		var u := float(c) / COLUMNS
		var side := absf(u * 2.0 - 1.0)
		var x := (u - 0.5) * wide_m
		# a crest is never straight: here the water leaps further, there less
		var ragged := sin(u * 11.0) * 0.16 + sin(u * 23.0 + 1.7) * 0.1 - side * side * 0.3
		var speed := LEAP_MS * (1.0 + ragged)
		var path := PackedVector3Array([Vector3(x, 0.03, LEAD_M), Vector3(x, 0.03, 0.0)])
		var y := 0.03
		var fall_ms := 0.0
		var gone := 0.0
		while y > -drop_m - SINK_M and gone < RUN_M:
			gone += STEP_M
			var t := STEP_M / speed
			var free := y - fall_ms * t - 0.5 * GRAVITY * t * t
			fall_ms += GRAVITY * t
			var at := x * (1.0 + SPREAD * gone)
			if under.is_valid():
				var bed := float(under.call(at, -gone)) + OVER_M
				if bed > free:
					fall_ms = clampf((y - bed) / t, 0.0, fall_ms)
					free = bed
			y = free
			path.append(Vector3(at, maxf(y, -drop_m - SINK_M), -gone))
		out.append(path)
	# At the sides the ground may keep the water from the pool: there it ends
	# where the middle has landed.
	var reach := -out[COLUMNS / 2][-1].z + 0.6
	for c in out.size():
		var n := out[c].size()
		while n > 4 and -out[c][n - 1].z > reach:
			n -= 1
		out[c].resize(n)
	return out


## The sheet along `paths`. COLOR.r: from the sides to the middle, COLOR.g:
## the share of the way down.
static func sheet(paths: Array[PackedVector3Array]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lines: Array[PackedVector3Array] = []
	var lengths := PackedFloat32Array()
	for path in paths:
		var way := PackedFloat32Array([0.0])
		for i in range(1, path.size()):
			way.append(way[i - 1] + path[i - 1].distance_to(path[i]))
		var line := PackedVector3Array()
		var i := 0
		for r in ROWS + 1:
			var at := way[-1] * r / ROWS
			while i < path.size() - 2 and way[i + 1] < at:
				i += 1
			var step := maxf(way[i + 1] - way[i], 1e-5)
			line.append(path[i].lerp(path[i + 1], clampf((at - way[i]) / step, 0.0, 1.0)))
		lines.append(line)
		lengths.append(way[-1])
	var last := paths.size() - 1
	for r in ROWS + 1:
		for c in paths.size():
			var t := float(r) / ROWS
			st.set_color(Color(1.0 - absf(float(c) / last * 2.0 - 1.0), t, 0.0))
			st.set_uv(Vector2(lines[c][0].x, t * lengths[c]))
			st.add_vertex(lines[c][r])
	for r in ROWS:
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


func _shown(mesh: Mesh, settings: Dictionary) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	for key: String in settings:
		m.set_shader_parameter(key, settings[key])
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.material_override = m
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.visibility_range_end = GONE_M
	return out


func _mist(wide_m: float, drop_m: float) -> CPUParticles3D:
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.gradient = Gradient.new()
	soft.gradient.set_color(0, Color.WHITE)
	soft.gradient.set_color(1, Color(1, 1, 1, 0))
	look.albedo_texture = soft
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (0.7 + 0.25 * drop_m)
	quad.material = look
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.3, Color(1, 1, 1, 0.16))
	var out := CPUParticles3D.new()
	out.mesh = quad
	out.amount = clampi(roundi(6.0 + drop_m * 4.0), 8, 32)
	out.lifetime = 2.2
	out.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	out.emission_box_extents = Vector3(wide_m * 0.4, 0.1, 0.4)
	out.direction = Vector3(0.0, 1.0, -0.5)
	out.spread = 30.0
	out.gravity = Vector3(0.0, -0.12, 0.0)
	out.initial_velocity_min = 0.25
	out.initial_velocity_max = 0.5 + 0.2 * drop_m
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
	if _wait > 0.0 or cam == null:
		return
	_wait = MIST_LOOK_S
	show_mist(cam.global_position)


## Mist only around `eye`.
func show_mist(eye: Vector3) -> void:
	for m in mist:
		var near := m.global_position.distance_to(eye) < MIST_M
		m.visible = near
		m.emitting = near
