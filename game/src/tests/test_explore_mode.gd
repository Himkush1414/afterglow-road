extends TestCase
## ExploreMode: off by default; on, needs, stamina and damage stand still, the
## meters are hidden and a new game begins at the place of its own.


func after_each() -> void:
	ExploreMode.forced = false


func test_it_is_off_without_the_argument() -> void:
	check(not ExploreMode.on(), "off")
	check_eq(ExploreMode.start(Vector3(3, 0, 4)), Vector3(3, 0, 4), "the usual start")
	check_eq(ExploreMode.yaw(Vector3.ZERO), 0.0, "the usual view")


func test_held_vitals_stay_full_and_nothing_hurts() -> void:
	var v := Vitals.new()
	check(v.setup(ContentDB.tuning("vitals")), ", ".join(v.errors))
	v.held = true
	v.run_to(0.0)
	v.run_to(60.0 * 24.0 * 30.0)
	v.hurt(500.0)
	check_eq(v.hurts, 0, "no hurt")
	var top := float(ContentDB.tuning("vitals").max)
	check_eq(v.health, top, "health")
	for need in Vitals.NEEDS:
		check_eq(v.get(need), top, need)
	v.held = false
	v.run_to(60.0 * 24.0 * 31.0)
	check(v.hunger < top, "counts again when it is off")


func test_endless_stamina_is_never_spent() -> void:
	var body := PlayerMotor.new()
	tree.root.add_child(body)
	var st := PlayerStamina.new()
	tree.root.add_child(st)
	check(body.setup(ContentDB.tuning("movement")), ", ".join(body.errors))
	check(st.setup(body, ContentDB.tuning("stamina")), ", ".join(st.errors))
	st.endless = true
	st.spend(st.max_value * 2.0)
	body.sprinting = true
	st.tick(100.0)
	check_eq(st.value, st.max_value, "full")
	check(body.sprint_allowed and body.jump_allowed, "may run and jump")
	st.endless = false
	st.spend(1.0)
	check(st.value < st.max_value, "counts again when it is off")
	st.free()
	body.free()


func test_a_new_game_in_explore_mode() -> void:
	ExploreMode.forced = true
	check_eq(await App.start_game("slot_1", true), OK)
	var g := Game.current
	if g.player == null:
		check(true, "skipped: content has no body scenes")
	else:
		check(g.player.vitals.held and g.player.stamina.endless, "nothing counts")
		check(not g.vitals_hud.visible, "no meters")
		var at := g.world.world_to_map(g.player.motor.global_position)
		var place := ExploreMode.start(at)
		check_near(Vector2(at.x, at.z).distance_to(Vector2(place.x, place.z)), 0.0, 1.0, "place")
		# a game saved elsewhere begins at the same place
		g.player.motor.global_position += Vector3(40.0, 0.0, 0.0)
		check_eq(SaveGame.save_slot("slot_1"), OK, "saved")
		check_eq(await App.start_game("slot_1", false), OK, "continued")
		var again := Game.current.world.world_to_map(Game.current.player.motor.global_position)
		check_near(Vector2(again.x - place.x, again.z - place.z).length(), 0.0, 1.0, "again")
	await App.show_title()
