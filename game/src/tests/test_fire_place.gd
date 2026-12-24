extends TestCase
## A fire in the world (09 §2, §5) with the made-up numbers of
## test_fire_visual: its parts, focus at fire priority, burning on the
## clock, the weather passed to the fire and its look.

const VIS := preload("res://src/tests/test_fire_visual.gd")

var _root: Node3D
var _items := {}
var _now := [0.0]


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_now = [0.0]


func after_each() -> void:
	_root.free()


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _cfg() -> Dictionary:
	var cfg := VIS.FIRE.duplicate(true)
	cfg.place_radius_m = 0.6
	return cfg


func _place() -> FirePlace:
	var p := FirePlace.new()
	p.name_key = "piece.test_fire"
	_root.add_child(p)
	var item_of := func(id: StringName) -> ItemDef: return _items.get(String(id))
	check(p.setup(_cfg(), "pit", VIS.FX, [], item_of), ", ".join(p.errors))
	p.clock_now = func() -> float: return _now[0]
	return p


func test_setup_builds_the_parts() -> void:
	var p := _place()
	check(p.get_meta(Interactable.META, null) == p.interactable, "focusable")
	check_eq(p.interactable.priority, Interactable.PRIORITY_FIRE, "fire priority")
	check_eq(p.interactable.name_key, "piece.test_fire", "its name")
	check(p.visual.fire == p.fire, "the look follows the fire")
	check(p.fire.cooking != null, "grill and pots set up")
	var shapes := p.find_children("*", "CollisionShape3D", false, false)
	check(
		(
			shapes.size() == 1
			and is_equal_approx(
				((shapes[0] as CollisionShape3D).shape as CylinderShape3D).radius, 0.6
			)
		),
		"a body of the tuned radius"
	)
	check(p.fire.is_in_group(FireSource.GROUP), "in the fire group")


func test_setup_refuses_missing_data() -> void:
	var p := FirePlace.new()
	_root.add_child(p)
	var none := func(_id: StringName) -> ItemDef: return null
	check(not p.setup(VIS.FIRE, "pit", VIS.FX, [], none), "no radius: refused")
	check(not p.errors.is_empty(), "with errors")


func test_burns_on_the_clock_in_the_weather() -> void:
	var p := _place()
	p.fire.add(_item("bark", 2.0, "T"))
	p.fire.add(_item("twig", 5.0, "K"))
	p.fire.ignite(0.0)
	p.weather_at = func(_pos: Vector3) -> Array: return [Vector3.FORWARD, 3.0, 0.2]
	_now[0] = 4.0
	await tree.process_frame
	await tree.process_frame
	check_near(p.fire.last_gmin, 4.0, 1e-6, "advanced to the clock")
	check_eq(p.fire.state, FireSource.State.BURNING, "the tinder burned")
	check_near(p.visual.rain_load, 0.2, 1e-6, "the look gets the rain")


func test_the_first_fire_picks_who_casts_shadows() -> void:
	var near := _place()
	var far := _place()
	far.position = Vector3(30.0, 0.0, 0.0)
	var cam := Camera3D.new()
	_root.add_child(cam)
	cam.make_current()
	for p: FirePlace in [near, far]:
		p.visual.light.show_level(3)
	far._pick_shadows(1.0)
	check(not far.visual.light.shadow_enabled, "only the first of the group picks")
	near._pick_shadows(1.0)
	check(near.visual.light.shadow_enabled and far.visual.light.shadow_enabled, "both cast them")
	near._phone = true
	near._pick_shadows(0.01)
	check(far.visual.light.shadow_enabled, "not picked again at once")
	near._pick_shadows(1.0)
	check(near.visual.light.shadow_enabled, "on a phone the nearer one")
	check(not far.visual.light.shadow_enabled, "and no other")


func test_smoke_stops_at_the_roof() -> void:
	var p := _place()
	p.fire.state = FireSource.State.BURNING
	var free := float(VIS.FX.smoke_life_s)
	var high := 0.8 * free * float(VIS.FX.smoke_rise_ms)
	var roof := StaticBody3D.new()
	roof.collision_layer = FirePlace.ROOFS
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 0.2, 4.0)
	shape.shape = box
	roof.add_child(shape)
	_root.add_child(roof)
	roof.position.y = high + 0.1
	await tree.physics_frame
	await tree.physics_frame
	p._look_for_roof(1.0)
	var low := p.visual.smoke.lifetime
	check_near(low, 0.8 * free, 1e-3, "up to the roof")
	roof.free()
	await tree.physics_frame
	p._look_for_roof(1.0)
	check_near(p.visual.smoke.lifetime, free, 1e-6, "open again")
