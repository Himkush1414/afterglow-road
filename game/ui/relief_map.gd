class_name ReliefMap
extends Control
## The land around the player as a small round relief in the corner: turned
## so that ahead is up, the compass on its rim, known places and ways on it.
## Below it stand the time and how long the light lasts. The map key opens it
## large with north up; there the wheel changes how much it shows.

## The place `at` (map metres, x and z) was clicked.
signal picked(at: Vector2)

const SHADER := "res://shaders/map_relief.gdshader"
const SMALL_PX := 232.0
const EDGE_PX := 18.0
const SMALL_M := 260.0
const BIG_SHARE := 0.84
const BIG_MIN_M := 250.0
const BIG_MAX_M := 4200.0
## In a larger world one can zoom out until this share of its side is the radius.
const WORLD_SHARE := 0.75
## Tilt of the view down onto the relief and its lens.
const SMALL_TILT := deg_to_rad(58.0)
const BIG_TILT := deg_to_rad(66.0)
const FOV := 26.0
const SMALL_QUADS := 110
const BIG_QUADS := 220
## The picture is drawn anew at most this often.
const DRAW_S := 1.0 / 30.0
## It is dark below this height of the sun.
const DARK_DEG := -6.0
const WAY_WIDTH_M := 0.011
const LETTERS := ["N", "E", "S", "W"]
const INK := Color(0.98, 0.96, 0.9)
const SHADE := Color(0.05, 0.07, 0.1, 0.55)
const NORTH_INK := Color(1.0, 0.45, 0.35)

var big := false
## Whether a click on the large map picks a place there; the mouse is free then.
var picks := false
## Metres from the middle to the rim of the large map.
var big_m := 1100.0

## Marks that come and go with what the player does, like the places.
var marks: Callable = func() -> Array[Dictionary]: return []

var _world: WorldData
var _clock: GameClock
var _motor: Node3D
var _cam: PlayerCamera
var _view := SubViewport.new()
var _eye := Camera3D.new()
var _land := MeshInstance3D.new()
var _paths := MeshInstance3D.new()
var _material := ShaderMaterial.new()
var _ways: Array[PackedVector2Array] = []
var _places: Array[Dictionary] = []
var _wait := 0.0
var _ways_at := Vector3.INF


## Adds the map for the player of `game` to its UI (once per player).
static func add_to(game: Game) -> void:
	var ui := game.get_node(^"UI")
	var old := ui.get_node_or_null(^"ReliefMap")
	if old != null:
		ui.remove_child(old)
		old.queue_free()
	var out := ReliefMap.new()
	out.name = "ReliefMap"
	ui.add_child(out)
	ui.move_child(out, 0)
	out.setup(game.world, game.clock, game.player.motor, game.player.cam, game.terrain)
	out.marks = OldHearths.marks_of.bind(game)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	_eye.fov = FOV
	_material.shader = load(SHADER)
	_land.material_override = _material
	var path := StandardMaterial3D.new()
	path.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	path.albedo_color = Color(1.0, 0.93, 0.74)
	path.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paths.material_override = path
	for n: Node in [_eye, _land, _paths]:
		_view.add_child(n)
	add_child(_view)


func setup(
	world: WorldData, clock: GameClock, motor: Node3D, cam: PlayerCamera, terrain: Terrain
) -> void:
	_world = world
	_clock = clock
	_motor = motor
	_cam = cam
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var step := world.height_of_code(1) - world.height_of_code(0)
	var p := {
		"ground_tex": terrain.height_texture(),
		"macro_tex": terrain.macro_texture,
		"water_levels": terrain.surface("water_levels"),
		"use_levels": terrain.surface("water_levels") != null,
		"sea_level": terrain.surface("sea_level"),
		"size_m": world.size_m,
		"sample_m": world.sample_m,
		"height_scale": step,
		"height_offset": -world.height_of_code(0),
	}
	for key: String in p:
		if p[key] != null:
			_material.set_shader_parameter(key, p[key])
	var doc: Variant = ContentDB.file_data(PlaceNotice.FILE)
	if doc is Dictionary:
		take(doc)
	InputRouter.intent.connect(_on_intent)
	_resize()


## Takes the places and ways of the content file.
func take(doc: Dictionary) -> void:
	_places.clear()
	_ways.clear()
	for place: Dictionary in doc.get("places", []):
		(
			_places
			. append(
				{
					"at": Vector2(float(place.map[0]), float(place.map[1])),
					"title": String(place.title),
					"tint": Color.html(String(place.get("tint", "#ffffff"))),
				}
			)
		)
	for way: Array in doc.get("ways", []):
		var line := PackedVector2Array()
		for q: Array in way:
			line.append(Vector2(float(q[0]), float(q[1])))
		_ways.append(line)


func _on_intent(action: StringName, _phase: StringName) -> void:
	if action == &"map" and is_visible_in_tree() and UiState.playing():
		big = not big
		MouseCapture.pointer = big and picks
		_resize()


func _unhandled_input(event: InputEvent) -> void:
	if not big or not event is InputEventMouseButton or not event.is_pressed():
		return
	var b := (event as InputEventMouseButton).button_index
	if b == MOUSE_BUTTON_LEFT and picks and _world != null:
		var v := disc_point((event as InputEventMouseButton).position - middle(), tilt_now())
		if v.length() <= 0.97:
			var m := _world.world_to_map(_motor.global_position)
			picked.emit(Vector2(m.x, m.z) + v * radius_m())
		get_viewport().set_input_as_handled()
	if b == MOUSE_BUTTON_WHEEL_UP or b == MOUSE_BUTTON_WHEEL_DOWN:
		big_m = clampf(big_m * (0.8 if b == MOUSE_BUTTON_WHEEL_UP else 1.25), BIG_MIN_M, widest_m())
		_ways_at = Vector3.INF
		_resize()
		get_viewport().set_input_as_handled()


## The largest radius the large map can be zoomed out to.
func widest_m() -> float:
	return maxf(BIG_MAX_M, _world.size_m * WORLD_SHARE) if _world != null else BIG_MAX_M


func side_px() -> float:
	return minf(size.x, size.y) * BIG_SHARE if big else SMALL_PX


func radius_m() -> float:
	return big_m if big else SMALL_M


## Middle of the map on the screen.
func middle() -> Vector2:
	return size * 0.5 if big else Vector2.ONE * (EDGE_PX + SMALL_PX * 0.5)


func _resize() -> void:
	var px := roundi(side_px() * (1.0 if big else 1.5))
	_view.size = Vector2i(px, px)
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE * radius_m() * 2.0
	mesh.subdivide_width = BIG_QUADS if big else SMALL_QUADS
	mesh.subdivide_depth = mesh.subdivide_width
	_land.mesh = mesh
	_land.custom_aabb = AABB(-Vector3.ONE * radius_m() * 2.0, Vector3.ONE * radius_m() * 4.0)
	_material.set_shader_parameter("radius_m", radius_m())
	_ways_at = Vector3.INF
	_wait = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and big and is_inside_tree():
		_resize()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or _world == null or not is_visible_in_tree() or not is_instance_valid(_motor):
		return
	_wait = DRAW_S
	look(_motor.global_position, 0.0 if big else _cam.yaw)
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


## Turns the relief so that `yaw` is up and puts engine position `at` into
## its middle.
func look(at: Vector3, yaw: float) -> void:
	var m := _world.world_to_map(at)
	var from := _world.corner_m
	_material.set_shader_parameter("focus", Vector3(m.x - from, m.z - from, m.y))
	_material.set_shader_parameter("exaggerate", 1.35)
	var tilt := BIG_TILT if big else SMALL_TILT
	var away := radius_m() / tan(deg_to_rad(FOV * 0.5)) * 1.12
	var view := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -tilt)
	_eye.near = away * 0.2
	_eye.far = away * 3.0
	_eye.transform = Transform3D(view, view.z * away)
	if _ways_at.distance_to(m) > radius_m() * 0.1:
		_ways_at = m
		_paths.mesh = _way_mesh(m)
	_paths.position = Vector3(_ways_at.x - m.x, (_ways_at.y - m.y) * 1.35, _ways_at.z - m.z)


## The ways near map position `m` as ribbons on the relief.
func _way_mesh(m: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := radius_m() * WAY_WIDTH_M * (0.35 if big else 0.6)
	var reach := radius_m() * 0.93
	var any := false
	var lift := radius_m() * 0.006
	for line in _ways:
		for i in line.size() - 1:
			var a := line[i] - Vector2(m.x, m.z)
			var b := line[i + 1] - Vector2(m.x, m.z)
			var parts := maxi(ceili(a.distance_to(b) / maxf(radius_m() * 0.03, 4.0)), 1)
			var side := (b - a).orthogonal().normalized() * half
			for k in parts:
				var p := a.lerp(b, float(k) / parts)
				var q := a.lerp(b, float(k + 1) / parts)
				if p.length() > reach or q.length() > reach:
					continue
				any = true
				var c: Array[Vector3] = []
				for v: Vector2 in [p - side, p + side, q - side, q + side]:
					c.append(Vector3(v.x, _relief_y(v, m) + lift, v.y))
				for j: int in [0, 1, 2, 1, 3, 2]:
					st.add_vertex(c[j])
	return st.commit() if any else null


func _relief_y(v: Vector2, m: Vector3) -> float:
	var e := _world.map_to_world(Vector3(m.x + v.x, 0.0, m.z + v.y))
	return (_world.height_at(e.x, e.z) - m.y) * 1.35


## Where map position `at` lies on the screen; on the rim when it is outside.
func on_screen(at: Vector2, focus: Vector2) -> Vector2:
	var v := (at - focus) / radius_m()
	return middle() + rim_point(v.limit_length(0.93), 0.0 if big else _cam.yaw, tilt_now())


func tilt_now() -> float:
	return BIG_TILT if big else SMALL_TILT


## A place on the unit disc (x east, y south) as seen on the tilted map
## turned by `yaw`, in pixels from its middle.
func rim_point(v: Vector2, yaw: float, tilt: float) -> Vector2:
	var t := v.rotated(yaw)
	# the same view as the camera's: nearer things are larger
	var far := 1.12 / tan(deg_to_rad(FOV * 0.5))
	var depth := far - t.y * cos(tilt)
	var scale := side_px() * 0.5 / tan(deg_to_rad(FOV * 0.5)) / depth
	return Vector2(t.x, t.y * sin(tilt)) * scale


## The other way round, with north up: which place on the unit disc is seen
## `px` pixels from the middle of the map.
func disc_point(px: Vector2, tilt: float) -> Vector2:
	var k := tan(deg_to_rad(FOV * 0.5))
	var o := px / (side_px() * 0.5 / k)
	var far := 1.12 / k
	var y := o.y * far / (sin(tilt) + o.y * cos(tilt))
	return Vector2(o.x * (far - y * cos(tilt)), y)


func _exit_tree() -> void:
	MouseCapture.pointer = false


func _draw() -> void:
	if _world == null or not is_instance_valid(_motor):
		return
	var c := middle()
	var yaw := 0.0 if big else _cam.yaw
	var font := get_theme_default_font()
	var rim := PackedVector2Array()
	for i in 73:
		rim.append(c + rim_point(Vector2.from_angle(TAU * i / 72.0) * 1.01, yaw, tilt_now()))
	if big:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.45))
	draw_colored_polygon(rim.slice(0, 72), SHADE)
	var half := Vector2.ONE * side_px() * 0.5
	draw_texture_rect(_view.get_texture(), Rect2(c - half, half * 2.0), false)
	draw_polyline(rim, Color(INK, 0.85), 2.0 if not big else 3.0, true)
	var m := _world.world_to_map(_motor.global_position)
	for place: Dictionary in _places + marks.call():
		_draw_place(font, place, Vector2(m.x, m.z))
	_draw_compass(font, c, yaw)
	_draw_me(c, _cam.yaw - yaw)
	_draw_time(font)


func _draw_compass(font: Font, c: Vector2, yaw: float) -> void:
	var px := 26 if big else 17
	for i in 24:
		var way := Vector2.UP.rotated(TAU * i / 24.0)
		var a := c + rim_point(way * 1.01, yaw, tilt_now())
		var b := c + rim_point(way * (1.045 if i % 6 else 1.0), yaw, tilt_now())
		if i % 6:
			draw_line(a, b, Color(INK, 0.7), 1.5, true)
	for i in 4:
		var at := c + rim_point(Vector2.UP.rotated(TAU * i / 4.0) * 1.0, yaw, tilt_now())
		draw_circle(at, px * 0.72, Color(0.08, 0.1, 0.13, 0.88), true, -1.0, true)
		_text(font, at, LETTERS[i], px, NORTH_INK if i == 0 else INK)


func _draw_place(font: Font, place: Dictionary, focus: Vector2) -> void:
	var at := on_screen(place.at, focus)
	var tint: Color = place.tint
	draw_circle(at, 7.0 if big else 4.5, Color(0.08, 0.1, 0.13, 0.9), true, -1.0, true)
	draw_circle(at, 5.0 if big else 3.0, tint, true, -1.0, true)
	if big:
		_text(font, at + Vector2(0.0, -20.0), tr(String(place.title)), 19, INK)


## An arrow in the middle that points where the player looks.
func _draw_me(c: Vector2, turn: float) -> void:
	var k := 1.5 if big else 1.0
	var shape: PackedVector2Array = [
		Vector2(0, -11), Vector2(7.5, 8), Vector2(0, 4), Vector2(-7.5, 8)
	]
	var out := PackedVector2Array()
	for p in shape:
		out.append(c + (p * k).rotated(-turn))
	draw_colored_polygon(out, Color(1.0, 0.98, 0.92))
	out.append(out[0])
	draw_polyline(out, Color(0.1, 0.1, 0.12, 0.9), 1.6, true)


## Time, the way of the day as a bar, and how long the light or the dark
## still lasts.
func _draw_time(font: Font) -> void:
	var wide := SMALL_PX if not big else 300.0
	var top := middle().y + side_px() * (0.5 if not big else 0.47) + 8.0
	var left := middle().x - wide * 0.5
	draw_style_box(_card(), Rect2(left, top, wide, 74.0))
	var hours := _clock.clock_hours()
	var dark := is_dark(hours)
	var c := Vector2(left + 24.0, top + 22.0)
	if dark:
		draw_circle(c, 9.0, Color(0.85, 0.89, 1.0), true, -1.0, true)
		draw_circle(c + Vector2(4.5, -3.0), 8.0, Color(0.09, 0.11, 0.15), true, -1.0, true)
	else:
		draw_circle(c, 7.0, Color(1.0, 0.82, 0.4), true, -1.0, true)
		for i in 8:
			var w := Vector2.from_angle(TAU * i / 8.0)
			draw_line(c + w * 9.5, c + w * 12.5, Color(1.0, 0.82, 0.4), 1.6, true)
	var clock := "%02d:%02d" % [_clock.hour, _clock.minute()]
	draw_string(font, Vector2(left + 44, top + 30), clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, INK)
	var left_h := hours_until(hours, not dark)
	var words := tr("map.dark_in" if not dark else "map.light_in").format(
		{"h": floori(left_h), "m": "%02d" % (floori(left_h * 60.0) % 60)}
	)
	draw_string(
		font,
		Vector2(left + 12, top + 68),
		words,
		HORIZONTAL_ALIGNMENT_CENTER,
		wide - 24.0,
		14,
		Color(INK, 0.9)
	)
	var bar := Rect2(left + 14.0, top + 41.0, wide - 28.0, 6.0)
	for i in 48:
		var lit := _clock.sun_elevation_deg(i * 0.5 + 0.25)
		var tone := Color(0.16, 0.2, 0.36).lerp(Color(1.0, 0.84, 0.48), smoothstep(-8.0, 6.0, lit))
		draw_rect(
			Rect2(
				bar.position + Vector2(bar.size.x * i / 48.0, 0),
				Vector2(bar.size.x / 48.0 + 0.5, 6)
			),
			tone
		)
	draw_circle(bar.position + Vector2(bar.size.x * hours / 24.0, 3.0), 5.5, INK, true, -1.0, true)


func is_dark(hours: float) -> bool:
	return _clock.sun_elevation_deg(hours) < DARK_DEG


## Game hours from clock time `hours` until it is dark (or light again).
func hours_until(hours: float, dark: bool) -> float:
	for i in 24 * 30:
		var h := i / 30.0
		if is_dark(fmod(hours + h, 24.0)) == dark:
			return h
	return 0.0


func _card() -> StyleBoxFlat:
	var out := StyleBoxFlat.new()
	out.bg_color = Color(0.05, 0.07, 0.1, 0.62)
	out.set_corner_radius_all(9)
	return out


func _text(font: Font, at: Vector2, words: String, px: int, ink: Color) -> void:
	var wide := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var p := at + Vector2(-wide.x * 0.5, px * 0.36)
	draw_string_outline(font, p, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, Color(0, 0, 0, 0.6))
	draw_string(font, p, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)
