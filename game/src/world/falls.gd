class_name Falls
extends Node3D
## Falling water where a stream goes down in steps (water.json "falls"): for
## each a curved sheet from the crest to the foot, foam where it lands and,
## near the camera, mist.

const SHADER := "res://shaders/falls.gdshader"
const COLUMNS := 14
const ROWS := 12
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
static func add_to(parent: Node, water: Water) -> void:
	if water.falls.is_empty():
		return
	var out := Falls.new()
	out.name = "Falls"
	parent.add_child(out)
	out.build(water.falls)


## Draws `falls`: [{at (engine position at the crest), dir, drop_m, width_m}].
func build(falls: Array[Dictionary]) -> void:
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
		node.add_child(_shown(sheet(wide, drop), {"speed": sqrt(2.0 * GRAVITY * drop) + 1.0}))
		var foam := _shown(_disc(foam_radius(wide, drop)), {"pool": true})
		(foam.material_override as ShaderMaterial).set_shader_parameter(
			"radius", foam_radius(wide, drop)
		)
		foam.position = Vector3(0.0, 0.04 - drop, -reach_m(drop))
		node.add_child(foam)
		if drop >= MIST_DROP_M:
			var spray := _mist(wide, drop)
			spray.position = foam.position + Vector3.UP * 0.2
			node.add_child(spray)
			mist.append(spray)


## How far from the crest the water lands.
static func reach_m(drop_m: float) -> float:
	return 0.35 + 0.42 * sqrt(drop_m)


static func foam_radius(wide_m: float, drop_m: float) -> float:
	return wide_m * 0.55 + 0.5 * sqrt(drop_m)


## The sheet of a fall `drop_m` high and `wide_m` wide, crest at the origin.
static func sheet(wide_m: float, drop_m: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var reach := reach_m(drop_m)
	for r in ROWS + 1:
		for c in COLUMNS + 1:
			var u := float(c) / COLUMNS
			var side := absf(u * 2.0 - 1.0)
			# a crest is never straight: here the water leaps further, there less
			var ragged := sin(u * 11.0) * 0.12 + sin(u * 23.0 + 1.7) * 0.07 - side * side * 0.18
			var t := float(r - 1) / (ROWS - 1)
			var at := Vector3((u - 0.5) * wide_m, 0.03, LEAD_M)
			if r > 0:
				at.y = 0.03 - (drop_m + SINK_M) * t * t
				at.z = -(reach + ragged * minf(drop_m, 2.0)) * t
			st.set_color(Color(1.0 - side, maxf(t, 0.0), 0.0))
			st.set_uv(Vector2(at.x, maxf(t, 0.0) * drop_m - (LEAD_M if r == 0 else 0.0)))
			st.add_vertex(at)
	for r in ROWS:
		for c in COLUMNS:
			var k := r * (COLUMNS + 1) + c
			for i: int in [k, k + 1, k + COLUMNS + 1, k + 1, k + COLUMNS + 2, k + COLUMNS + 1]:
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
