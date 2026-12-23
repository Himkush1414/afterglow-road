extends TestCase
## Focus prompt and reticle (12 §2): texts from the focused interactable,
## hold line only with a hold action, hidden without focus, glyph follows
## the device; hidden outside play, even while paused; the player's
## interactor focuses what its camera looks at.

var _prompt: InteractionPrompt
var _root: Node3D


func before_each() -> void:
	_prompt = InteractionPrompt.new()
	tree.root.add_child(_prompt)
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_prompt.free()
	_root.free()
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE


func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame


func _interactable(hold: String) -> Interactable:
	var it := Interactable.new()
	it.name_key = "prompt.look"
	it.primary_key = "prompt.take"
	it.hold_key = hold
	return it


func test_texts_and_visibility() -> void:
	var it := _interactable("prompt.carry")
	_prompt.show_focus(it)
	check(_prompt.name_label.is_visible_in_tree(), "shown with focus")
	check_eq(_prompt.name_label.text, tr("prompt.look"), "name")
	check_eq(_prompt.action_label.text, tr("prompt.take"), "action")
	check_eq(
		_prompt.hold_label.text, tr("prompt.hold").format({"action": tr("prompt.carry")}), "hold"
	)
	check(_prompt.hold_label.is_visible_in_tree(), "hold line shown")
	check_eq(_prompt.action_glyph.text, InputRouter.glyph_text(&"interact"), "glyph")
	it.hold_key = ""
	_prompt.show_focus(it)
	check(not _prompt.hold_label.is_visible_in_tree(), "no hold line without a hold action")
	_prompt.show_focus(null)
	check(not _prompt.name_label.is_visible_in_tree(), "hidden without focus")
	it.free()


func test_follows_what_the_object_offers() -> void:
	var it := _interactable("prompt.carry")
	_prompt.show_focus(it)
	it.primary_key = "prompt.cook"
	it.hold_key = ""
	_prompt._process(0.1)
	check_eq(_prompt.action_label.text, tr("prompt.cook"))
	check(not _prompt.hold_label.is_visible_in_tree(), "no hold action any more")
	it.primary_key = ""
	_prompt._process(0.1)
	check(not _prompt.action_label.is_visible_in_tree(), "no lone glyph without an action")
	it.free()


func test_hidden_outside_play_even_while_paused() -> void:
	var it := _interactable("")
	_prompt.show_focus(it)
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	tree.paused = true
	await _frames(2)  # process_frame comes before the nodes' _process
	check(not _prompt.name_label.is_visible_in_tree(), "hidden under a panel")
	UiState.set_mode(UiState.Mode.GAME)
	tree.paused = false
	await _frames(2)
	check(_prompt.name_label.is_visible_in_tree(), "back with the focus in play")
	UiState.reset()
	it.free()


func test_glyph_follows_the_device() -> void:
	var it := _interactable("")
	_prompt.show_focus(it)
	var keyboard := _prompt.action_glyph.text
	InputRouter.device = InputRouter.Device.GAMEPAD
	InputRouter.device_changed.emit(InputRouter.device)
	check_eq(_prompt.action_glyph.text, tr("glyph.pad.%d" % JOY_BUTTON_X), "pad glyph")
	check(_prompt.action_glyph.text != keyboard, "changed from the keyboard glyph")
	InputRouter.device = InputRouter.Device.TOUCH
	InputRouter.device_changed.emit(InputRouter.device)
	check(not _prompt.action_glyph.visible, "no glyph on touch")
	it.free()


func test_minimal_fades_until_the_focus_changes() -> void:
	var it := _interactable("")
	_prompt.fade.idle_s = 6.0
	_prompt.fade.fade_s = 0.5
	_prompt.minimal = true
	_prompt.show_focus(it)
	_prompt._process(0.0)
	_prompt._process(7.0)
	check_eq(_prompt._box.modulate.a, 0.0, "same focus: faded out")
	check_eq(_prompt.modulate.a, 1.0, "the reticle stays")
	_prompt.show_focus(null)
	_prompt._process(0.1)
	check_eq(_prompt._box.modulate.a, 1.0, "focus changed: shown again")
	_prompt._process(7.0)
	InputRouter.device = InputRouter.Device.GAMEPAD
	_prompt._process(0.1)
	check_eq(_prompt._box.modulate.a, 1.0, "device changed: shown again")
	_prompt.minimal = false
	_prompt._process(60.0)
	check_eq(_prompt._box.modulate.a, 1.0, "setting off: stays")
	it.free()


func test_the_reticle_rings_when_a_swing_would_strike() -> void:
	var reach := [false]
	_prompt.can_strike = func() -> bool: return reach[0]
	_prompt.show_focus(null)
	_prompt._process(0.1)
	check(not _prompt.ring(), "a dot")
	reach[0] = true
	_prompt._process(0.1)
	check(_prompt.ring(), "a ring in reach")
	reach[0] = false
	_prompt._process(0.1)
	check(not _prompt.ring(), "a dot again")


func test_player_focuses_what_it_looks_at() -> void:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return
	var player := Player.new()
	player.reads_input = false
	_root.add_child(player)
	if not check(player.setup(Appearance.default_of(cust), cust), ", ".join(player.errors)):
		return
	player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	player.cam.reads_input = false
	_prompt.follow(player.interactor)
	var box := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	box.add_child(shape)
	var it := _interactable("")
	it.priority = Interactable.PRIORITY_ITEM
	box.add_child(it)
	_root.add_child(box)
	for i in 3:
		await tree.process_frame
	var eye := player.cam.global_position
	box.global_position = eye + Vector3(0, 0, -1.5)  # yaw 0 looks along -Z
	await tree.physics_frame
	await tree.physics_frame
	player.update_focus()
	check(player.interactor.focused == it, "focused the box in front")
	check(_prompt.focused == it, "prompt follows")
	box.global_position = eye + Vector3(0, 0, 1.5)  # behind
	await tree.physics_frame
	await tree.physics_frame
	player.update_focus()
	check(player.interactor.focused == null, "nothing behind")
	check(_prompt.focused == null, "prompt hidden")
