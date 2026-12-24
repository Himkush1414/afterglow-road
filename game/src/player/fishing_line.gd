class_name FishingLine
extends Node3D
## What is seen of a cast (PlayerFishing): the float that flies out, bobs,
## dips at a bite and comes in with the fish, the line from the tip of the rod
## to it, and rings on the water.

const SHADER := "res://shaders/afloat.gdshader"
## Radius and height of the float's outline from below (m).
const PROFILE: Array[Vector2] = [
	Vector2(0.0, -0.06),
	Vector2(0.016, -0.035),
	Vector2(0.026, 0.0),
	Vector2(0.026, 0.001),
	Vector2(0.018, 0.028),
	Vector2(0.005, 0.04),
	Vector2(0.004, 0.11),
	Vector2(0.0, 0.112)
]
const FLOAT_SIDES := 10
const FLOAT_RED := Color("#b8432f")
const FLOAT_PALE := Color("#e6dfcc")
const LINE := Color(0.85, 0.83, 0.76, 0.7)
const RING := Color(0.9, 0.95, 1.0, 0.45)
const LINE_PARTS := 14
## How far a slack line hangs through (m).
const SAG_M := 0.5
## The flying float rises this far above the straight way (m).
const ARC_M := 0.9
const RINGS := 3
const RING_S := 1.6
const RING_M := 0.55
const RING_SIDES := 28
## The fish is out of the water from this share of pulling in.
const OUT_AT := 0.35

var _rod: Node3D
var _tip := Vector3.ZERO
var _spot := Vector3.ZERO
var _flies_at := 0.0
var _step := PlayerFishing.Step.CAST
var _share := 0.0
var _t := 0.0
var _stir := 0.0
var _float := Node3D.new()
var _fish: Node3D
var _cord := ImmediateMesh.new()
var _cord_mat: ShaderMaterial
var _wave_m := 0.0
var _rings: Array[MeshInstance3D] = []


## `rod`: the held visual, its tip at the end of +Y; the float lands at
## `spot` and leaves the rod at the share `flies_at` of the cast; the water there
## goes up and down by `wave_m`.
func setup(rod: Node3D, spot: Vector3, flies_at: float, wave_m: float) -> void:
	_wave_m = wave_m
	_rod = rod
	_spot = spot
	_flies_at = flies_at
	_tip = rod.transform.affine_inverse() * WorldItem.bounds_of(rod).end
	_tip = Vector3(0.0, _tip.y, 0.0)
	top_level = true
	process_priority = 100  # after the body has moved the rod


func _ready() -> void:
	add_child(_float)
	_float.add_child(_mesh(_ball(), _paint(Color.WHITE)))
	add_child(_mesh(_cord, null))
	_cord_mat = _paint(LINE)
	for i in RINGS:
		var ring := _mesh(_ring(), _paint(RING))
		(ring.material_override as ShaderMaterial).render_priority = 1
		ring.position = _spot + Vector3.UP * 0.012
		ring.visible = false
		_rings.append(ring)
		add_child(ring)
	_place()


## Shows `step` of the cast, `share` (0..1) of it done.
func show_step(step: PlayerFishing.Step, share: float) -> void:
	if step != _step and step != PlayerFishing.Step.REEL:
		_stir = RING_S * (1.0 if step == PlayerFishing.Step.WAIT else 2.0)
	_step = step
	_share = share


## Hangs what `fish` (an animal id) gives on the line.
func hook(fish: StringName) -> void:
	var animal := ContentDB.animal(fish)
	if animal == null or animal.drops.is_empty():
		return
	var item := ContentDB.item(StringName(animal.drops[0].item))
	if item == null:
		return
	_fish = Node3D.new()
	var visual := WorldItem.visual_of(item)
	var box := WorldItem.bounds_of(visual)
	# hangs with its longest side down from the float
	var long := box.size.max_axis_index()
	if long == Vector3.AXIS_X:
		visual.rotation.z = PI * 0.5
	elif long == Vector3.AXIS_Z:
		visual.rotation.x = PI * 0.5
	visual.position = Vector3(0.0, -box.size[long] * 0.5 - 0.08, 0.0)
	_fish.add_child(visual)
	_float.add_child(_fish)


func _process(delta: float) -> void:
	_t += delta
	_stir = maxf(_stir - delta, 0.0)
	_place()


func _place() -> void:
	if not is_instance_valid(_rod) or not _rod.is_inside_tree():
		return
	var tip := _rod.global_transform * _tip
	var at := _spot
	var sag := SAG_M
	match _step:
		PlayerFishing.Step.CAST:
			var u := clampf((_share - _flies_at) / (1.0 - _flies_at), 0.0, 1.0)
			at = (
				(tip + Vector3.DOWN * 0.25).lerp(_spot, u)
				+ Vector3.UP * ARC_M * 4.0 * u * (1.0 - u)
			)
			sag *= u * u
		PlayerFishing.Step.WAIT:
			at.y += 0.006 * sin(_t * 2.3) + 0.004 * sin(_t * 3.7)
		PlayerFishing.Step.BITE:
			at.y -= 0.03 + 0.05 * absf(sin(_t * 9.0))
			sag *= 0.3
			_stir = maxf(_stir, 0.1)
		PlayerFishing.Step.REEL:
			var u := smoothstep(OUT_AT, 1.0, _share)
			var side := Vector3(tip.z - _spot.z, 0.0, _spot.x - tip.x).normalized()
			at += side * 0.3 * sin(_t * 7.0) * (1.0 - u)
			at.y -= 0.05
			at = at.lerp(tip + Vector3.DOWN * 0.5, u)
			sag = 0.0
			_stir = maxf(_stir, 0.1) if u <= 0.0 else _stir
	_float.global_position = at
	if _fish != null:
		_fish.visible = _share >= OUT_AT
		_fish.rotation = Vector3(0.25 * sin(_t * 17.0), _t * 2.0, 0.2 * sin(_t * 13.0))
	_draw_cord(tip, at + Vector3.UP * 0.035, sag)
	_draw_rings()


func _draw_cord(from: Vector3, to: Vector3, sag: float) -> void:
	sag = minf(sag, maxf(from.y - to.y, 0.0) * 0.25)  # never below the float
	_cord.clear_surfaces()
	_cord.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, _cord_mat)
	for i in LINE_PARTS + 1:
		var u := float(i) / LINE_PARTS
		_cord.surface_set_normal(Vector3.UP)
		_cord.surface_set_color(Color.WHITE)
		_cord.surface_set_uv2(Vector2(u, 0.0))
		_cord.surface_add_vertex(from.lerp(to, u) + Vector3.DOWN * sag * 4.0 * u * (1.0 - u))
	_cord.surface_end()


func _draw_rings() -> void:
	for i in RINGS:
		var u := fposmod(_t / RING_S + float(i) / RINGS, 1.0)
		var ring := _rings[i]
		ring.visible = _stir > 0.0
		ring.scale = Vector3.ONE * RING_M * maxf(u, 0.05)
		var mat := ring.material_override as ShaderMaterial
		mat.set_shader_parameter("tint", Color(RING, RING.a * (1.0 - u) * minf(_stir / 0.5, 1.0)))


## A flat ring of radius 1 that fades out to both sides.
static func _ring() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv2(Vector2.ONE)
	for k in 3:
		for i in RING_SIDES + 1:
			var a := TAU * i / RING_SIDES
			st.set_normal(Vector3.UP)
			st.set_color(Color(1, 1, 1, 1.0 if k == 1 else 0.0))
			st.add_vertex(Vector3(cos(a), 0.0, sin(a)) * (0.8 + 0.1 * k))
	_index_rows(st, 3, RING_SIDES)
	return st.commit()


func _paint(colour: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("tint", colour)
	mat.set_shader_parameter("wave_m", _wave_m)
	return mat


## A pear-shaped float: red above the water, pale below, a stalk on top.
static func _ball() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv2(Vector2.ONE)
	for k in PROFILE.size():
		var row: Vector2 = PROFILE[k]
		for i in FLOAT_SIDES + 1:
			var a := TAU * i / FLOAT_SIDES
			st.set_normal(Vector3(cos(a), signf(row.y) * 0.5, sin(a)).normalized())
			st.set_color((FLOAT_RED if row.y > 0.0 else FLOAT_PALE).srgb_to_linear())
			st.add_vertex(Vector3(cos(a) * row.x, row.y, sin(a) * row.x))
	_index_rows(st, PROFILE.size(), FLOAT_SIDES)
	return st.commit()


static func _index_rows(st: SurfaceTool, rows: int, sides: int) -> void:
	var row := sides + 1
	for k in rows - 1:
		for i in sides:
			var a := k * row + i
			for v: int in [a, a + row, a + 1, a + 1, a + row, a + row + 1]:
				st.add_index(v)


static func _mesh(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m
