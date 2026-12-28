extends TestCase
## ReliefMap: what lies where on the tilted map, and how long the light lasts.

var _map: ReliefMap


func before_each() -> void:
	_map = ReliefMap.new()
	tree.root.add_child(_map)


func after_each() -> void:
	_map.free()


func test_ahead_is_up_on_the_small_map() -> void:
	var tilt := _map.tilt_now()
	var north := _map.rim_point(Vector2.UP, 0.0, tilt)
	check(north.y < -40.0 and absf(north.x) < 0.01, "looking north, north is up: %s" % north)
	# looking east (yaw -90 degrees): north lies to the left
	north = _map.rim_point(Vector2.UP, -PI / 2.0, tilt)
	check(north.x < -40.0 and absf(north.y) < 1.0, "looking east, north is left: %s" % north)


func test_near_things_are_drawn_larger() -> void:
	var tilt := _map.tilt_now()
	var far := -_map.rim_point(Vector2.UP, 0.0, tilt).y
	var near := _map.rim_point(Vector2.DOWN, 0.0, tilt).y
	check(near > far, "%.0f px near, %.0f px far" % [near, far])
	check(near < ReliefMap.SMALL_PX * 0.5, "inside the picture")


func test_the_whole_disc_is_seen_by_the_camera() -> void:
	_map.size = Vector2(1600, 900)
	for open: bool in [false, true]:
		_map.big = open
		for i in 12:
			var p := _map.rim_point(Vector2.from_angle(TAU * i / 12.0), 0.3, _map.tilt_now())
			check(maxf(absf(p.x), absf(p.y)) <= _map.side_px() * 0.5, "%s: %s" % [open, p])


func test_a_click_finds_the_place_that_is_seen_there() -> void:
	_map.size = Vector2(1600, 900)
	_map.big = true
	for i in 12:
		var v := Vector2.from_angle(TAU * i / 12.0) * (0.1 + 0.07 * i)
		var back := _map.disc_point(_map.rim_point(v, 0.0, _map.tilt_now()), _map.tilt_now())
		check(back.distance_to(v) < 0.001, "%s comes back as %s" % [v, back])


func test_how_long_the_light_lasts() -> void:
	var clock := GameClock.new()
	tree.root.add_child(clock)
	clock.configure(ContentDB.tuning("clock"))
	if not check(clock.is_configured(), "clock"):
		clock.free()
		return
	_map._clock = clock
	var noon := _map.hours_until(12.0, true)
	check(noon > 3.0 and noon < 12.0, "dark %.1f h after twelve" % noon)
	check(_map.is_dark(12.0 + noon) and not _map.is_dark(12.0 + noon - 0.1), "just then")
	check(_map.hours_until(0.0, false) > 1.0, "and light in the morning")
	clock.free()


func test_the_map_key_opens_and_closes_it() -> void:
	check_eq(await App.start_game("slot_1", true), OK)
	var map := Game.current.get_node_or_null(^"UI/ReliefMap") as ReliefMap
	if map == null:
		check(Game.current.player == null, "a player has a map")
		await App.show_title()
		return
	InputRouter.intent.emit(&"map", &"press")
	check(map.big, "large")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	for i in 20:
		map._unhandled_input(wheel)
	check(map.big_m >= Game.current.world.size_m * 0.7, "the whole world fits: %d m" % map.big_m)
	InputRouter.intent.emit(&"map", &"press")
	check(not map.big, "small again")
	await App.show_title()
