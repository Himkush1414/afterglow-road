extends TestCase
## DevTools, BirdView and SpotNotes: the developer's keys of ExploreMode.


func after_each() -> void:
	ExploreMode.forced = false


func test_bearings() -> void:
	check_eq(SpotNotes.bearing(0.0), 0.0, "yaw 0 looks north")
	check_near(SpotNotes.bearing(-PI / 2.0), 90.0, 1e-3, "right of it is east")
	check_eq(SpotNotes.compass(92.0), "E")
	check_eq(SpotNotes.compass(350.0), "N")


func test_two_marks_make_a_place() -> void:
	var n := SpotNotes.new()
	n.path = "user://spots_test.txt"
	DirAccess.remove_absolute(n.path)
	check_eq(n.mark(Vector3(100, 5, 200), 0.0), "", "the first corner says nothing")
	var line := n.mark(Vector3(140, 7, 170), 90.0)
	for part: String in ["x 120", "z 185", "height 6", "40 x 30 m", "90 E"]:
		check(line.contains(part), "%s in '%s'" % [part, line])
	n.mark(Vector3(1, 0, 1), 0.0)
	check(n.mark(Vector3(1.5, 0, 1), 0.0).contains("area point"), "a point")
	check_eq(FileAccess.get_file_as_string(n.path).strip_edges().split("\n").size(), 2, "both kept")
	DirAccess.remove_absolute(n.path)


func test_the_view_from_above() -> void:
	var b := BirdView.new()
	tree.root.add_child(b)
	b.ground = func(x: float, _z: float) -> float: return 50.0 if x > 5.0 else 10.0
	b.tilt = deg_to_rad(45.0)
	b.away_m = 100.0
	b.place()
	check_near(b.focus.y, 10.0, 1e-3, "the point lies on the ground")
	check_near(b.global_position.distance_to(b.focus), 100.0, 1e-2, "distance")
	check(
		(-b.global_basis.z).dot((b.focus - b.global_position).normalized()) > 0.999, "looks at it"
	)
	b.push(Vector2(1.0, 0.0), 1.0)
	b.tilt = BirdView.TILT_MIN
	b.place()
	check_near(b.focus.y, 50.0, 1e-3, "and follows the ground")
	check(b.global_position.y >= 52.0, "never under the ground")
	b.zoom(-1000.0)
	check_eq(b.away_m, BirdView.NEAR_M, "nearest")
	b.free()


func test_a_body_that_is_put_somewhere_does_not_fall() -> void:
	var m := PlayerMotor.new()
	tree.root.add_child(m)
	m.setup(ContentDB.tuning("movement"))
	m._air_top_y = 500.0
	m.velocity = Vector3(3, -20, 0)
	m.put(Vector3(1, 2, 3))
	check_eq(m.velocity, Vector3.ZERO)
	check_eq(m._air_top_y, 2.0, "no fall from before")
	var plain := func(boost: float) -> float:
		m.boost = boost
		m.move = Vector2(0, -1)
		return m.target_velocity().length()
	check_near(float(plain.call(2.0)), 2.0 * float(plain.call(1.0)), 1e-4, "boost")
	m.free()


func test_the_keys_in_a_game() -> void:
	check_eq(await App.start_game("slot_1", true), OK)
	check(not Game.current.has_node(^"UI/DevTools"), "not in the usual game")
	ExploreMode.forced = true
	check_eq(await App.start_game("slot_1", true), OK)
	var g := Game.current
	if g.player == null:
		check(true, "skipped: content has no body scenes")
		await App.show_title()
		return
	var d: DevTools = g.get_node(^"UI/DevTools")
	var p := g.player
	var from := g.clock.now_gmin
	d.act(&"later")
	check_near(g.clock.now_gmin - from, 60.0, 1.0, "an hour on")
	d.act(&"stop_time")
	check(g.clock.paused, "time stands")
	var state := g.weather.state
	d.act(&"weather")
	check(g.weather.state != state, "other weather")
	d.act(&"above")
	check(d.is_above() and not p.reads_input, "from above")
	d.above.focus += Vector3(30, 0, 0)
	d.act(&"go")
	check(not d.is_above() and p.reads_input and p.cam.current, "back on the ground")
	check_near(p.motor.global_position.x, d.above.focus.x, 0.01, "at that point")
	d.act(&"fly")
	check(d.flying and not p.motor.can_process(), "flies")
	d.act(&"fly")
	check(p.motor.can_process(), "walks again")
	d._give_tool()
	p.release_held()
	d.act(&"tool")
	var tool := StringName(ContentDB.tuning("explore").get("tool", ""))
	if ContentDB.item(tool) != null:
		check(p.held_stack != null and p.held_stack.def.id == tool, "tool in the hand")
		var dur := p.held_stack.dur
		for i in 50:
			p.tools.use.wear_hit(p.held_stack)
		check_eq(p.held_stack.dur, dur, "it does not wear")
		p.belt.stow()
		d._give_tool()
		check(p.held_stack == null, "put away, the hands stay empty")
		check_eq(p.inventory.count_of(tool), 1, "one of it in the bag")
	for part: String in ["X ", "Z ", "direction", "time"]:
		check(d.panel_text().contains(part), part)
	await App.show_title()
