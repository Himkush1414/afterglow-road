extends Node3D
## Review frames of the whole fire look (09 §8): eight real fires on a grey
## floor, each a FireSource built from the first tinder (T), kindling (K)
## and fuel (F) items of the content with a FireVisual bound to it: laid,
## igniting, burning at level 2 (kindling only), 3 and 4, level 4 in wind,
## level 4 in the same wind and rain, embers, and out. The wind blows away
## from the camera, so a leaning flame stays in its own screen column. The
## fire type is the content's type that takes T, K and F with the highest
## heat. A night frame and a day frame.
## Checks (night): the bright flame pixels rise from laid through levels
## 2, 3 and 4; the rainy level-4 fire shows under 70 % of the dry one in
## the same wind. By day on desktop, with flames and particles hidden, the
## haze above the level-2 and level-3 fires keeps the mean brightness behind
## it (shift under 0.02). At night the fire lights the floor in front of
## the level-4 fire: brighter with the lights on than hidden (shift over
## FLOOR_LIT).
## Then the camera pulls back for a night and a day frame of a fire shown
## at the top level of the tuning tables (no content fire with tinder
## reaches it) beside the level-4 fire: the top fire draws more bright
## flame pixels than level 4, and no bright pixel touches the frame's top
## edge.
## Needs a display:
##   tools/godot.sh res://scenes/debug/fire_review.tscn [--rendering-method mobile] \
##       -- [--out <dir>]
## Prints one line per fire, then RESULT PASS or FAIL (exit 0 or 1).

const NAMES: Array[String] = ["laid", "igniting", "l2", "l3", "l4", "wind", "rain", "embers", "out"]
const GAP_M := 1.4
const HALF_W := 0.6
const TOP_M := 1.6
const FLAME := 0.85
const RAIN_LOAD := 0.6
const WIND_MS := 6.0
## Clamped to the last entry of every level table.
const TOP_LEVEL := 1000
## Share of the frame height, from the top, that must stay free of flame.
const TOP_EDGE := 0.02
## Least mean brightness the fire lights add to the floor before the
## level-4 fire, from FLOOR_NEAR to FLOOR_FAR metres toward the camera.
const FLOOR_LIT := 0.02
const FLOOR_NEAR := 0.8
const FLOOR_FAR := 2.0

var _cam: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
var _out := ""
var _bad := 0
var _cfg := {}
var _kind := ""
var _items := {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("fire review: needs a display (run without --headless)")
		get_tree().quit(3)
		return
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	_out = args[i + 1] if i >= 0 and i + 1 < args.size() else ""
	_cfg = ContentDB.tuning("fire")
	if not _pick_content():
		printerr("fire review: the content has no fire type or T, K and F items")
		get_tree().quit(2)
		return
	_stage()
	var phone := RenderingServer.get_current_rendering_method() == "mobile"
	var looks: Array = []
	for k in NAMES.size():
		var f := _fire(NAMES[k])
		var v := FireVisual.new()
		if not v.setup(ContentDB.tuning("fire_fx"), phone, ContentDB.item, k):
			printerr("fire review: fire_fx tuning missing")
			get_tree().quit(2)
			return
		v.position.x = (k - (NAMES.size() - 1) * 0.5) * GAP_M
		add_child(v)
		add_child(f)
		if NAMES[k] == "wind" or NAMES[k] == "rain":
			v.set_weather(Vector3.FORWARD, WIND_MS, RAIN_LOAD if NAMES[k] == "rain" else 0.0)
		v.bind(f)
		looks.append(v)
		print(
			(
				"%s: state %s, level %d, %d pieces"
				% [
					NAMES[k],
					FireSource.State.keys()[f.state],
					f.heat_level(),
					v.pieces.slots.size()
				]
			)
		)
	FireVisual.pick_shadows(looks, _cam.global_position, phone)
	_set_day(false)
	var night := await _shot("night")
	var counts := {}
	for k in NAMES.size():
		counts[NAMES[k]] = _bright(night, looks[k].position.x)
	print("night flame px: %s" % counts)
	_expect(counts.laid == 0, "a laid fire draws no flame")
	_expect(counts.l2 > counts.laid, "level 2 draws a flame")
	_expect(counts.l3 > counts.l2, "level 3 more than level 2")
	_expect(counts.l4 > counts.l3, "level 4 more than level 3")
	_expect(counts.rain < counts.wind * 0.7, "rain shows less flame than the same wind")
	for v: FireVisual in looks:
		v.light.visible = false
	var unlit := await _shot("night_no_light")
	for v: FireVisual in looks:
		v.refresh()
	var lit_x: float = looks[NAMES.find("l4")].position.x
	var floor_shift := _floor_shift(night, unlit, lit_x)
	print("night floor brightness from the fire light l4: %.4f" % floor_shift)
	_expect(floor_shift > FLOOR_LIT, "the fire light lights the floor")
	_set_day(true)
	await _shot("day")
	if not phone:
		for v: FireVisual in looks:
			v.set_process(false)
			for part: Node3D in [v.flame, v.embers, v.smoke, v.steam]:
				part.visible = false
		var hazy := await _shot("day_haze_only")
		for v: FireVisual in looks:
			v.haze.visible = false
		var bare := await _shot("day_no_haze")
		for name: String in ["l2", "l3"]:
			var v: FireVisual = looks[NAMES.find(name)]
			var shift := _mean_shift(hazy, bare, v.position.x, v.haze.position.y, v.haze.height_m)
			print("day haze brightness shift %s: %.4f" % [name, shift])
			_expect(absf(shift) < 0.02, "the haze keeps the brightness behind it (%s)" % name)
	await _top_frames(looks[NAMES.find("l4")], phone)
	print("RESULT %s" % ("PASS" if _bad == 0 else "FAIL"))
	get_tree().quit(0 if _bad == 0 else 1)


## The hottest fire type taking T, K and F, and its first item of each.
func _pick_content() -> bool:
	var best := -1
	var types: Dictionary = _cfg.get("types", {})
	for kind: String in types:
		var t: Dictionary = types[kind]
		var classes: Array = t.get("classes", [])
		if classes.has("T") and classes.has("K") and classes.has("F") and int(t.max_heat) > best:
			best = int(t.max_heat)
			_kind = kind
	for id: Variant in ContentDB.ids("items"):
		var def := ContentDB.item(StringName(str(id)))
		if def != null and def.fuel_gmin > 0.0 and not _items.has(def.fuel_class):
			_items[def.fuel_class] = def
	return _kind != "" and _items.has(&"T") and _items.has(&"K") and _items.has(&"F")


## A fire brought to the state named `what` by burning in game minutes.
func _fire(what: String) -> FireSource:
	var f := FireSource.new()
	f.setup(_cfg, _kind)
	f.add(_items[&"T"])
	for k in 2:
		f.add(_items[&"K"])
	if what == "laid":
		return f
	f.ignite(0.0)
	var tinder_gmin: float = _items[&"T"].fuel_gmin
	if what == "igniting":
		f.advance_to(tinder_gmin * 0.5)
		return f
	f.advance_to(tinder_gmin + 0.01)
	var want := (
		{"l2": 2, "l3": 3, "l4": 4, "wind": 4, "rain": 4, "embers": 2, "out": 2}[what] as int
	)
	while f.heat_level() < want and f.add(_items[&"F"]) == FireSource.OK:
		pass
	if what == "embers" or what == "out":
		var goal := FireSource.State.EMBERS if what == "embers" else FireSource.State.OUT
		var t := f.last_gmin
		while f.state != goal and t < 10000.0:
			t += 0.5
			f.advance_to(t)
	return f


func _stage() -> void:
	var env := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = _env
	add_child(env)
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	add_child(_sun)
	_sun.rotation_degrees = Vector3(-40.0, 30.0, 0.0)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.33, 0.3)
	floor_mesh.material_override = mat
	add_child(floor_mesh)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 2.2, 8.0), Vector3(0.0, 0.5, 0.0))
	_cam.make_current()


func _set_day(day: bool) -> void:
	_sun.visible = day
	_env.background_color = Color(0.55, 0.7, 0.9) if day else Color(0.01, 0.01, 0.02)
	_env.ambient_light_color = Color(0.6, 0.65, 0.75) if day else Color(0.02, 0.02, 0.04)
	_env.ambient_light_energy = 0.6 if day else 0.3


## Night and day frames of a top-level fire beside `l4`, the camera pulled
## back; every other fire is hidden.
func _top_frames(l4: FireVisual, phone: bool) -> void:
	var top := FireVisual.new()
	top.setup(ContentDB.tuning("fire_fx"), phone, ContentDB.item, NAMES.size())
	add_child(top)
	top.set_process(false)
	top.flame.show_level(TOP_LEVEL)
	top.light.show_level(TOP_LEVEL)
	top.embers.show_level(TOP_LEVEL)
	top.smoke.show_level(TOP_LEVEL)
	top.ground.show_level(TOP_LEVEL)
	top.haze.show_level(TOP_LEVEL)
	var h := top.flame.height_of(TOP_LEVEL)
	for child: Node in get_children():
		if child is FireVisual and child != l4 and child != top:
			(child as FireVisual).visible = false
	l4.set_process(true)
	for part: Node3D in [l4.flame, l4.embers, l4.smoke, l4.steam, l4.haze]:
		part.visible = true
	l4.position.x = -(h * 0.5 + 1.5)
	_cam.look_at_from_position(Vector3(0.0, h * 0.5, h * 2.2 + 4.0), Vector3(0.0, h * 0.45, 0.0))
	FireVisual.pick_shadows([l4, top], _cam.global_position, phone)
	_set_day(false)
	var night := await _shot("top_night")
	var n_top := _bright(night, 0.0, h * 0.5, h * 1.2)
	var n_l4 := _bright(night, l4.position.x)
	print("top flame %.1f m: %d px, level 4: %d px" % [h, n_top, n_l4])
	_expect(n_top > n_l4, "the top level draws more flame than level 4")
	var edge := 0
	for py in int(night.get_height() * TOP_EDGE):
		for px in night.get_width():
			if night.get_pixel(px, py).get_luminance() > FLAME:
				edge += 1
	_expect(edge == 0, "the top flame fits in the frame (%d px at the top edge)" % edge)
	_set_day(true)
	await _shot("top_day")


## Pixels brighter than FLAME in the screen box above the fire at `x`, of
## half width `half_w` and height `top_m` metres.
func _bright(img: Image, x: float, half_w := HALF_W, top_m := TOP_M) -> int:
	var p := _cam.unproject_position(Vector3(x - half_w, 0.0, 0.0))
	var q := _cam.unproject_position(Vector3(x + half_w, top_m, 0.0))
	var box := _screen_box(img, p, q)
	var n := 0
	for py in range(box.position.y, box.end.y):
		for px in range(box.position.x, box.end.x):
			if img.get_pixel(px, py).get_luminance() > FLAME:
				n += 1
	return n


## Mean luminance of `a` minus `b` in the screen box of half width 0.2 m
## from `y0` up `h` metres above the fire at `x`.
func _mean_shift(a: Image, b: Image, x: float, y0: float, h: float) -> float:
	var p := _cam.unproject_position(Vector3(x - 0.2, y0, 0.0))
	var q := _cam.unproject_position(Vector3(x + 0.2, y0 + h, 0.0))
	var box := _screen_box(a, p, q)
	var sum := 0.0
	var n := 0
	for py in range(box.position.y, box.end.y):
		for px in range(box.position.x, box.end.x):
			sum += a.get_pixel(px, py).get_luminance() - b.get_pixel(px, py).get_luminance()
			n += 1
	return sum / maxf(n, 1.0)


## Mean luminance of `a` minus `b` on the floor in front of the fire at
## `x`: half width HALF_W, from FLOOR_NEAR to FLOOR_FAR toward the camera.
func _floor_shift(a: Image, b: Image, x: float) -> float:
	var p := _cam.unproject_position(Vector3(x - HALF_W, 0.0, FLOOR_FAR))
	var q := _cam.unproject_position(Vector3(x + HALF_W, 0.0, FLOOR_NEAR))
	var box := _screen_box(a, p, q)
	var sum := 0.0
	for py in range(box.position.y, box.end.y):
		for px in range(box.position.x, box.end.x):
			sum += a.get_pixel(px, py).get_luminance() - b.get_pixel(px, py).get_luminance()
	return sum / maxf(box.get_area(), 1.0)


## The screen box from bottom-left `p` to top-right `q`, cut to `img`.
func _screen_box(img: Image, p: Vector2, q: Vector2) -> Rect2i:
	var box := Rect2i(Vector2i(int(p.x), int(q.y)), Vector2i(int(q.x - p.x), int(p.y - q.y)))
	return box.abs().intersection(Rect2i(Vector2i.ZERO, img.get_size()))


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_bad += 1
		print("FAIL %s" % what)


func _shot(tag: String) -> Image:
	for f in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if _out != "":
		var method := RenderingServer.get_current_rendering_method()
		img.save_png(_out.path_join("review_%s_%s.png" % [tag, method]))
	return img
