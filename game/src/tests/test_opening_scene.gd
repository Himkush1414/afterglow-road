extends TestCase
## The opening: its timeline, and that the player can move after it.


func test_the_eyes_open_after_two_blinks() -> void:
	check_eq(OpeningScene.at(OpeningScene.OPEN, 0.0), 0.0, "dark at first")
	check(OpeningScene.at(OpeningScene.OPEN, 2.0) > 0.2, "first look")
	check_eq(OpeningScene.at(OpeningScene.OPEN, 2.8), 0.0, "closed again")
	check_near(OpeningScene.at(OpeningScene.OPEN, 3.6), 0.5, 0.001, "second look")
	check_eq(OpeningScene.at(OpeningScene.OPEN, OpeningScene.LENGTH_S), 1.0, "awake")
	for keys: Array in [OpeningScene.BLUR, OpeningScene.GLOW, OpeningScene.ROLL_DEG]:
		check_eq(OpeningScene.at(keys, OpeningScene.LENGTH_S), 0.0, "nothing is left at the end")
	check_eq(OpeningScene.at(OpeningScene.RISE, OpeningScene.LENGTH_S), 1.0, "standing")


func test_the_player_can_move_afterwards() -> void:
	await App.start_game("slot_1", true)
	var g := Game.current
	if g.player == null or ContentDB.tuning("opening").is_empty():
		check(true, "skipped: no body scenes or no opening")
		return
	var scene := OpeningScene.play(g)
	check(not g.player.reads_input, "held still while it plays")
	var eye := g.world.height_at(g.player.motor.global_position.x, g.player.motor.global_position.z)
	for t: float in [0.5, 4.5, 7.0, 12.0]:
		scene.show_at(t)
		check(scene.get_child(0).global_position.y > eye + 0.2, "above the ground at %.1f s" % t)
	var hud := g.toasts
	check_eq(hud.modulate.a, 0.0, "no interface")
	check_eq(hud.process_mode, Node.PROCESS_MODE_DISABLED, "and nothing brings it back")
	scene.finish()
	check_eq(hud.process_mode, Node.PROCESS_MODE_INHERIT, "the interface runs again")
	check(g.player.reads_input and g.player.cam.reads_input, "free")
	check(g.player.cam.current, "sees through the own eyes")
	check(g.player.body.visible, "body shown")


func test_only_a_deliberate_key_skips() -> void:
	var walk := InputEventKey.new()
	walk.keycode = KEY_W
	walk.physical_keycode = KEY_W
	walk.pressed = true
	check(not OpeningScene.skips(walk), "walking does not")
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	check(OpeningScene.skips(tap), "a tap does")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	check(OpeningScene.skips(enter), "confirm does")
	enter.pressed = false
	check(not OpeningScene.skips(enter), "letting go does not")
