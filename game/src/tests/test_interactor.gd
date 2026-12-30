extends TestCase
## Interactor focus rules (12 §2): priority, then distance; occlusion by the
## first body on the view ray; reach; radius by platform and aim assist;
## blocked; one signal per change. The eye sits at the origin looking -Z.

var _root: Node3D
var _it: Interactor
var _changes := 0


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_it = Interactor.new()
	_root.add_child(_it)
	_changes = 0
	_it.focus_changed.connect(func(_o: Interactable, _n: Interactable) -> void: _changes += 1)


func after_each() -> void:
	_root.free()


func _cfg() -> Dictionary:
	return ContentDB.tuning("interaction")


## A box body of `size` at `pos`; with `priority` >= 0 it is interactable.
func _box(pos: Vector3, size: Vector3, priority := -1) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if priority >= 0:
		var it := Interactable.new()
		it.priority = priority
		body.add_child(it)
	_root.add_child(body)
	body.global_position = pos
	return body


## An interactable area of `size` at `pos`.
func _area(pos: Vector3, size: Vector3, priority: int) -> Area3D:
	var area := Area3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	var it := Interactable.new()
	it.priority = priority
	area.add_child(it)
	_root.add_child(area)
	area.global_position = pos
	return area


func _focus() -> Node:
	return _it.focused.get_parent() if _it.focused else null


func _update() -> void:
	await tree.physics_frame
	await tree.physics_frame
	_it.update(_root.get_world_3d().direct_space_state, Vector3.ZERO, Vector3.FORWARD)


func test_setup_names_missing_keys() -> void:
	check(not _it.setup({}, false, 0.0), "empty config refused")
	check_eq(_it.errors.size(), Interactor.KEYS.size(), "one error per key")


func test_nearest_of_equal_priority_wins() -> void:
	check(_it.setup(_cfg(), false, 0.0), ", ".join(_it.errors))
	var near := _box(Vector3(0, 0, -1.0), Vector3(0.2, 0.2, 0.2), Interactable.PRIORITY_ITEM)
	var far := _box(Vector3(0.05, 0, -1.8), Vector3(0.6, 0.6, 0.2), Interactable.PRIORITY_ITEM)
	await _update()
	check_eq(_focus(), near, "nearest item")
	near.queue_free()
	await _update()
	check_eq(_focus(), far, "the other once the nearest is gone")


func test_item_wins_over_its_surface_and_fire_over_fuel() -> void:
	check(_it.setup(_cfg(), false, 0.0), ", ".join(_it.errors))
	# a table top just below the view line, nearer than the item lying on it
	var table := _box(
		Vector3(0, -0.1, -1.2), Vector3(1.0, 0.14, 1.0), Interactable.PRIORITY_SURFACE
	)
	var item := _box(Vector3(0, 0, -1.5), Vector3(0.1, 0.06, 0.1), Interactable.PRIORITY_ITEM)
	await _update()
	check_eq(_focus(), item, "item over the table it lies on")
	table.free()
	item.free()
	# a fuel piece sticking out of the fire toward the eye: nearer than the
	# fire's area, which does not stop the view ray
	var fuel := _box(Vector3(0, 0, -0.95), Vector3(0.1, 0.1, 0.1), Interactable.PRIORITY_ITEM)
	await _update()
	check_eq(_focus(), fuel, "the fuel piece alone")
	var fire := _area(Vector3(0, 0, -1.1), Vector3(0.2, 0.2, 0.2), Interactable.PRIORITY_FIRE)
	await _update()
	check_eq(_focus(), fire, "fire over its fuel piece")


func test_hidden_and_out_of_reach_objects_are_not_focused() -> void:
	var cfg := _cfg()
	check(_it.setup(cfg, false, 0.0), ", ".join(_it.errors))
	var wall := _box(Vector3(0, 0, -1.0), Vector3(2, 2, 0.1))
	var behind := _box(Vector3(0, 0, -1.6), Vector3(0.3, 0.3, 0.3), Interactable.PRIORITY_FIRE)
	await _update()
	check_eq(_focus(), null, "nothing behind a wall")
	wall.free()
	await _update()
	check_eq(_focus(), behind, "visible once the wall is gone")
	behind.global_position = Vector3(0, 0, -(float(cfg.reach_m) + 0.5))
	await _update()
	check_eq(_focus(), null, "nothing beyond the reach")


func test_radius_by_platform_and_aim_assist() -> void:
	var cfg := _cfg()
	var off := (float(cfg.radius_desktop_m) + float(cfg.radius_phone_m)) * 0.5 + 0.05
	check(_it.setup(cfg, false, 0.0), ", ".join(_it.errors))
	check_near(_it.radius_m, float(cfg.radius_desktop_m), 1e-6, "desktop radius")
	var side := _box(Vector3(off, 0, -1.2), Vector3(0.1, 0.1, 0.1), Interactable.PRIORITY_ITEM)
	await _update()
	check_eq(_focus(), null, "desktop misses an item %.2f m off the line" % (off - 0.05))
	check(_it.setup(cfg, true, 0.0), ", ".join(_it.errors))
	check_near(_it.radius_m, float(cfg.radius_phone_m), 1e-6, "phone radius")
	await _update()
	check_eq(_focus(), side, "phone catches it")
	check(_it.setup(cfg, true, 1.0), ", ".join(_it.errors))
	check_near(_it.radius_m, float(cfg.aim_assist_max_m), 1e-6, "aim assist clamped high")
	check(_it.setup(cfg, true, 0.001), ", ".join(_it.errors))
	check_near(_it.radius_m, float(cfg.aim_assist_min_m), 1e-6, "aim assist clamped low")
	check(_it.setup(cfg, false, 0.2), ", ".join(_it.errors))
	check_near(_it.radius_m, float(cfg.radius_desktop_m), 1e-6, "no aim assist on desktop")


func test_blocked_and_disabled_clear_the_focus_once() -> void:
	check(_it.setup(_cfg(), false, 0.0), ", ".join(_it.errors))
	var item := _box(Vector3(0, 0, -1.0), Vector3(0.2, 0.2, 0.2), Interactable.PRIORITY_ITEM)
	var it := Interactable.of(item)
	await _update()
	check(it.focused, "focused flag set")
	await _update()
	check_eq(_changes, 1, "one signal while the focus stays")
	_it.blocked = true
	await _update()
	check_eq(_focus(), null, "no focus while blocked")
	check(not it.focused, "focused flag cleared")
	check_eq(_changes, 2, "one signal for the loss")
	_it.blocked = false
	it.enabled = false
	await _update()
	check_eq(_focus(), null, "a disabled interactable is skipped")


func test_focus_overlay_on_every_mesh_and_restored() -> void:
	var body := _box(Vector3(0, 0, -1.0), Vector3(0.2, 0.2, 0.2), Interactable.PRIORITY_ITEM)
	var a := MeshInstance3D.new()
	var b := MeshInstance3D.new()
	var own := StandardMaterial3D.new()
	b.material_overlay = own
	var card := MeshInstance3D.new()
	card.mesh = QuadMesh.new()
	a.add_child(card)
	body.add_child(a)
	a.add_child(b)
	var it := Interactable.of(body)
	for phone: bool in [false, true]:
		Interactable.phone = phone
		it.set_focused(true)
		var want := Interactable.highlight_material()
		check(a.material_overlay == want and b.material_overlay == want, "overlay on both meshes")
		check(card.material_overlay == null, "none on a flat card")
		var shader := Interactable.PULSE_SHADER if phone else Interactable.RIM_SHADER
		check(want.shader == shader, "phone %s: right shader" % phone)
		it.set_focused(false)
		check(a.material_overlay == null and b.material_overlay == own, "own overlays back")
	Interactable.phone = OS.has_feature("mobile")
	it.set_focused(true)
	it.free()
	check(b.material_overlay == own, "restored when the component goes")


func test_a_part_that_goes_away_leaves_no_highlight_behind() -> void:
	var body := _box(Vector3(0.0, 0.0, -2.0), Vector3.ONE, 1)
	var gone := MeshInstance3D.new()
	var stays := MeshInstance3D.new()
	body.add_child(gone)
	body.add_child(stays)
	var it := Interactable.of(body)
	it.set_focused(true)
	check(stays.material_overlay != null, "highlighted")
	gone.free()
	it.set_focused(false)
	check(stays.material_overlay == null, "the other part is as before")


## Kilometres from the origin the numbers are coarser: the sweep's touch is
## then often still short of the face.
func test_a_flat_face_far_out_is_found_from_every_distance() -> void:
	check(_it.setup(_cfg(), false, 0.0))
	var eye := Vector3(1362.0, 102.57, 6960.7)
	var post := _box(eye, Vector3(0.5, 2.35, 0.5), 0)
	var space := _root.get_world_3d().direct_space_state
	var missed: Array[String] = []
	for tilt: float in [0.0, 0.1, -0.22]:
		var dir := Vector3(0.0, tilt, -1.0).normalized()
		for i in 60:
			var away := 0.75 + i * 0.022
			post.global_position = eye + Vector3(0.0, -0.4, -away)
			await tree.physics_frame
			if _it.pick(space, eye, dir) == null:
				missed.append("%.2f at %.3f" % [tilt, away])
	check(missed.is_empty(), "%d missed: %s" % [missed.size(), ", ".join(missed.slice(0, 6))])
