extends Node3D
## Flame cards (09 §8): four fires at heat levels 1..4 in a row, with the
## content "fire_fx" tuning, on a black background. Checks: level 1 (glow
## only) draws nothing; each higher level draws flame pixels and reaches
## higher on screen than the level below; with wind toward +x the top of the
## tallest flame moves to +x. Embers (flames hidden): fires at levels 2 and 4
## both draw embers above the base, more at level 4. Smoke (embers removed,
## a sun added): a dry and a wet level-3 fire both draw smoke. Ground (smoke
## removed, a grey floor added): a level-3 glow is warmer and brighter than
## bare floor; a scorch mark with its ash bed is darker. Haze (a checkered
## wall behind): on desktop the screen behind the haze of a level-4 fire
## differs from the same frame without it; on the phone path no haze is
## built. Steam (wall and haze removed): full rain on a lit fire changes the
## frame above it; on an unlit fire nothing shows. Pieces (steam removed):
## the first kindling (K) and fuel (F) items of the content, fresh in one
## fire and mostly burned in another; the burned ones collapse and draw
## darker. The phone path is used on the Mobile renderer.
## Needs a display:
##   tools/godot.sh res://scenes/debug/fire_check.tscn [--rendering-method mobile] \
##       -- [--out <dir>]
## Prints one line per part, then RESULT PASS or FAIL (exit 0 or 1).

const XS := [-3.0, -1.0, 1.0, 3.0]
const HALF_W := 0.9
const TOP_M := 1.8
const BRIGHT := 0.25
const WIND_MS := 8.0

var _cam: Camera3D
var _flames: Array[FireFlame] = []
var _out := ""
var _bad := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("fire check: needs a display (run without --headless)")
		get_tree().quit(3)
		return
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	_out = args[i + 1] if i >= 0 and i + 1 < args.size() else ""
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	add_child(env)
	var phone := RenderingServer.get_current_rendering_method() == "mobile"
	for k in XS.size():
		var f := FireFlame.new()
		add_child(f)
		if not f.setup(ContentDB.tuning("fire_fx"), phone, float(k)):
			printerr("fire check: fire_fx tuning missing")
			get_tree().quit(2)
			return
		f.position = Vector3(XS[k], 0.0, 0.0)
		f.show_level(k + 1)
		_flames.append(f)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 1.0, 6.0), Vector3(0.0, 0.7, 0.0))
	_cam.make_current()
	print("path: %s, cards %d" % ["phone" if phone else "desktop", _flames[0].cards.size()])
	var calm := await _shot("calm")
	var last_top := -1
	for k in XS.size():
		var m: Dictionary = _measure(calm, XS[k])
		print("level %d: %d px, top %d px" % [k + 1, m.count, m.top])
		if k == 0:
			_expect(m.count == 0, "level 1 draws no flame")
		else:
			_expect(m.count > 0, "level %d draws a flame" % (k + 1))
			_expect(m.top > last_top, "level %d reaches higher than level %d" % [k + 1, k])
			last_top = m.top
	for f in _flames:
		f.set_wind(Vector3.RIGHT, WIND_MS)
	var windy := await _shot("wind")
	var x_calm: float = _measure(calm, XS[3]).top_x
	var x_wind: float = _measure(windy, XS[3]).top_x
	print("level 4 top x: calm %.1f, wind %.1f" % [x_calm, x_wind])
	_expect(x_wind > x_calm + 2.0, "the top leans downwind")
	await _check_embers(phone)
	await _check_smoke(phone)
	await _check_ground()
	await _check_haze(phone)
	await _check_steam()
	await _check_pieces()
	print("RESULT %s" % ("PASS" if _bad == 0 else "FAIL"))
	get_tree().quit(0 if _bad == 0 else 1)


func _check_embers(phone: bool) -> void:
	var counts: Array[int] = []
	for k in _flames.size():
		_flames[k].visible = false
	for k: int in [1, 3]:
		var e := FireEmbers.new()
		e.add_to_group(&"fire_check_embers")
		add_child(e)
		e.setup(ContentDB.tuning("fire_fx"), phone)
		e.position = Vector3(XS[k], 0.0, 0.0)
		e.show_level(k + 1)
	for f in 120:
		await get_tree().process_frame
	var img := await _shot("embers")
	for k: int in [1, 3]:
		var m: Dictionary = _measure(img, XS[k])
		counts.append(m.count)
		print("embers level %d: %d px" % [k + 1, m.count])
	_expect(counts[0] > 0, "level 2 draws embers")
	_expect(counts[1] > counts[0], "level 4 draws more embers than level 2")


func _check_smoke(phone: bool) -> void:
	for e in get_tree().get_nodes_in_group(&"fire_check_embers"):
		e.queue_free()
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	var wets := {1: 0.0, 3: 1.0}
	for k: int in wets:
		var s := FireSmoke.new()
		s.add_to_group(&"fire_check_smoke")
		add_child(s)
		s.setup(ContentDB.tuning("fire_fx"), phone)
		s.position = Vector3(XS[k], 0.0, 0.0)
		s.show_level(3, wets[k])
	for f in 180:
		await get_tree().process_frame
	var img := await _shot("smoke")
	for k: int in wets:
		var n: int = _measure(img, XS[k], 0.08).count
		print("smoke wetness %.0f: %d px" % [wets[k], n])
		_expect(n > 0, "smoke drawn (wetness %.0f)" % wets[k])


func _check_ground() -> void:
	for s in get_tree().get_nodes_in_group(&"fire_check_smoke"):
		s.queue_free()
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30.0, 30.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.45, 0.45)
	plane.material = mat
	floor_mesh.mesh = plane
	add_child(floor_mesh)
	var hot := FireGround.new()
	hot.add_to_group(&"fire_check_ground")
	add_child(hot)
	hot.setup(ContentDB.tuning("fire_fx"))
	hot.position = Vector3(XS[1], 0.0, 0.0)
	hot.show_level(3)
	var cold := FireGround.new()
	cold.add_to_group(&"fire_check_ground")
	add_child(cold)
	cold.setup(ContentDB.tuning("fire_fx"))
	cold.position = Vector3(XS[3], 0.0, 0.0)
	cold.mark_scorched()
	cold.show_ash(true)
	var img := await _shot("ground")
	var bare := _spot(img, Vector3(XS[2], 0.0, 0.0))
	var glow := _spot(img, Vector3(XS[1], 0.0, 0.0))
	var mark := _spot(img, Vector3(XS[3] + 0.6, 0.0, 0.0))
	print("ground: bare %s, glow %s, scorch %s" % [bare, glow, mark])
	_expect(glow.r > bare.r + 0.05 and glow.r > glow.b + 0.05, "the glow is warm and bright")
	_expect(mark.get_luminance() < bare.get_luminance() - 0.05, "the scorch mark is dark")


func _check_haze(phone: bool) -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var on := ((x / 4) + (y / 4)) % 2 == 0
			img.set_pixel(x, y, Color.WHITE if on else Color(0.1, 0.1, 0.1))
	var wall_mat := StandardMaterial3D.new()
	wall_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wall_mat.albedo_texture = ImageTexture.create_from_image(img)
	wall_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 4.0)
	quad.material = wall_mat
	var wall := MeshInstance3D.new()
	wall.add_to_group(&"fire_check_haze")
	wall.mesh = quad
	wall.position = Vector3(XS[1], 1.5, -1.0)
	add_child(wall)
	var haze := FireHaze.new()
	haze.add_to_group(&"fire_check_haze")
	add_child(haze)
	haze.setup(ContentDB.tuning("fire_fx"), phone)
	haze.position.x = XS[1]
	haze.show_level(4)
	if phone:
		_expect(not haze.enabled and not haze.visible, "no haze on the phone path")
		return
	var with := await _shot("haze")
	haze.visible = false
	var without := await _shot("no_haze")
	var a := _cam.unproject_position(Vector3(XS[1] - 0.3, haze.position.y + 0.3, 0.0))
	var b := _cam.unproject_position(
		Vector3(XS[1] + 0.3, haze.position.y + haze.height_m - 0.3, 0.0)
	)
	var diff := 0.0
	var n := 0
	for y in range(int(minf(a.y, b.y)), int(maxf(a.y, b.y))):
		for x in range(int(minf(a.x, b.x)), int(maxf(a.x, b.x))):
			var c1 := with.get_pixel(x, y)
			var c2 := without.get_pixel(x, y)
			diff += absf(c1.r - c2.r) + absf(c1.g - c2.g) + absf(c1.b - c2.b)
			n += 1
	diff /= maxi(n, 1)
	print("haze: mean difference %.4f over %d px" % [diff, n])
	_expect(diff > 0.02, "the haze bends the screen behind it")


func _check_steam() -> void:
	for n in get_tree().get_nodes_in_group(&"fire_check_haze"):
		n.queue_free()
	var before := await _shot("no_steam")
	var lit := FireSteam.new()
	lit.add_to_group(&"fire_check_steam")
	add_child(lit)
	lit.setup(ContentDB.tuning("fire_fx"))
	lit.position.x = XS[1]
	lit.show_rain(1.0, true)
	var cold := FireSteam.new()
	cold.add_to_group(&"fire_check_steam")
	add_child(cold)
	cold.setup(ContentDB.tuning("fire_fx"))
	cold.position.x = XS[3]
	cold.show_rain(1.0, false)
	for f in 60:
		await get_tree().process_frame
	var after := await _shot("steam")
	var d_lit := _box_diff(before, after, XS[1])
	var d_cold := _box_diff(before, after, XS[3])
	print("steam: lit %.4f, unlit %.4f" % [d_lit, d_cold])
	_expect(d_lit > 0.01, "rain on a lit fire steams")
	_expect(d_cold < 0.001, "an unlit fire does not steam")


func _check_pieces() -> void:
	for group: StringName in [&"fire_check_steam", &"fire_check_ground"]:
		for n in get_tree().get_nodes_in_group(group):
			n.queue_free()
	var kinds := {}
	for id: Variant in ContentDB.ids("items"):
		var def := ContentDB.item(StringName(str(id)))
		if def != null and not kinds.has(def.fuel_class) and def.fuel_class in [&"K", &"F"]:
			kinds[def.fuel_class] = def
	if kinds.size() < 2:
		_expect(false, "the content has kindling and fuel items")
		return
	var before := await _shot("no_pieces")
	var lay: Array = []
	for i in 6:
		lay.append([kinds[&"K"] if i < 3 else kinds[&"F"], 1.0])
	var fresh := FirePieces.new()
	add_child(fresh)
	fresh.setup(ContentDB.tuning("fire_fx"))
	fresh.position.x = XS[1]
	fresh.show_pieces(lay)
	var old := FirePieces.new()
	add_child(old)
	old.setup(ContentDB.tuning("fire_fx"))
	old.position.x = XS[3]
	var worn: Array = []
	for p: Array in lay:
		worn.append([p[0], 0.2])
	old.show_pieces(worn)
	var img := await _shot("pieces")
	var a := _darkened(before, img, XS[1])
	var b := _darkened(before, img, XS[3])
	var flat := true
	for i in old.slots.size():
		flat = flat and old.collapsed(i)
	print("pieces: darkened px fresh %d, burned %d, %d shown" % [a, b, fresh.slots.size()])
	_expect(fresh.slots.size() == 6, "six pieces shown")
	_expect(flat, "80 %% burned pieces collapse")
	_expect(b > a + 50, "burned pieces draw dark")


## Pixels at least 0.25 darker in `after` than in `before`, in the screen
## box around the fire at `x`.
func _darkened(before: Image, after: Image, x: float) -> int:
	var p := _cam.unproject_position(Vector3(x - 1.5, 0.0, 0.0))
	var q := _cam.unproject_position(Vector3(x + 1.5, TOP_M, 0.0))
	var n := 0
	for py in range(int(minf(p.y, q.y)), int(maxf(p.y, q.y)) + 8):
		for px in range(int(minf(p.x, q.x)), int(maxf(p.x, q.x))):
			var l0 := before.get_pixel(px, py).get_luminance()
			if after.get_pixel(px, py).get_luminance() < l0 - 0.25:
				n += 1
	return n


## Mean RGB difference of two frames in the screen box around the fire at x.
func _box_diff(a: Image, b: Image, x: float) -> float:
	var p := _cam.unproject_position(Vector3(x - HALF_W, 0.0, 0.0))
	var q := _cam.unproject_position(Vector3(x + HALF_W, TOP_M, 0.0))
	var diff := 0.0
	var n := 0
	for py in range(int(minf(p.y, q.y)), int(maxf(p.y, q.y))):
		for px in range(int(minf(p.x, q.x)), int(maxf(p.x, q.x))):
			var c1 := a.get_pixel(px, py)
			var c2 := b.get_pixel(px, py)
			diff += absf(c1.r - c2.r) + absf(c1.g - c2.g) + absf(c1.b - c2.b)
			n += 1
	return diff / maxi(n, 1)


## Mean colour of a 9 x 9 px spot around the screen point of `p`.
func _spot(img: Image, p: Vector3) -> Color:
	var c := _cam.unproject_position(p)
	var sum := Color(0, 0, 0, 0)
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var x := clampi(int(c.x) + dx, 0, img.get_width() - 1)
			var y := clampi(int(c.y) + dy, 0, img.get_height() - 1)
			sum += img.get_pixel(x, y)
	return sum / 81.0


func _expect(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_bad += 1


func _shot(tag: String) -> Image:
	for f in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if _out != "":
		var method := RenderingServer.get_current_rendering_method()
		img.save_png(_out.path_join("fire_%s_%s.png" % [tag, method]))
	return img


## Bright pixels in the screen box around the fire at `x`: their count, the
## height of the highest one above the base (px) and the mean x of the top
## 10 % of the flame.
func _measure(img: Image, x: float, bright := BRIGHT) -> Dictionary:
	var a := _cam.unproject_position(Vector3(x - HALF_W, 0.0, 0.0))
	var b := _cam.unproject_position(Vector3(x + HALF_W, TOP_M, 0.0))
	var x0 := clampi(int(minf(a.x, b.x)), 0, img.get_width() - 1)
	var x1 := clampi(int(maxf(a.x, b.x)), 0, img.get_width() - 1)
	var y0 := clampi(int(minf(a.y, b.y)), 0, img.get_height() - 1)
	var y1 := clampi(int(maxf(a.y, b.y)), 0, img.get_height() - 1)
	var count := 0
	var top_y := y1 + 1
	for y in range(y0, y1 + 1):
		for px in range(x0, x1 + 1):
			if img.get_pixel(px, y).get_luminance() > bright:
				count += 1
				top_y = mini(top_y, y)
	var band := maxi(1, int((y1 - top_y) * 0.1))
	var sum := 0.0
	var n := 0
	for y in range(top_y, mini(top_y + band, y1) + 1):
		for px in range(x0, x1 + 1):
			if img.get_pixel(px, y).get_luminance() > bright:
				sum += px
				n += 1
	return {"count": count, "top": y1 - top_y if count > 0 else 0, "top_x": sum / maxi(n, 1)}
