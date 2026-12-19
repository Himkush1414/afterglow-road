extends TestCase
## Player: builds its parts from the content and turns intents into the
## motor's wishes (18 §3.2): move, yaw, walk, jump, crouch toggle and hold,
## sprint hold and toggle (Q-146).

const ACTIONS: Array[StringName] = [
	&"move_forward", &"walk", &"jump", &"crouch", &"crouch_hold", &"sprint"
]

var _root: Node3D
var _player: Player


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_player = Player.new()
	_player.reads_input = false  # the test calls apply_intents itself
	_root.add_child(_player)


func after_each() -> void:
	for a in ACTIONS:
		Input.action_release(a)
	Settings.set_value("controls", "toggle_crouch", false)
	Settings.set_value("controls", "toggle_sprint", false)
	_root.free()


func _setup() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	var ok := _player.setup(Appearance.default_of(cust), cust)
	check(ok, ", ".join(_player.errors))
	return ok


func _tap(action: StringName) -> void:
	Input.action_press(action)
	_player.apply_intents()
	Input.action_release(action)
	_player.apply_intents()


func test_builds_every_part() -> void:
	if not _setup():
		return
	for part: Node in [_player.motor, _player.cam, _player.body, _player.hands, _player.stamina]:
		check(part != null and part.is_inside_tree(), "part in the tree: %s" % part)
	check(_player.body.skeleton != null, "body has a skeleton")
	check(_player.process_physics_priority < _player.motor.process_physics_priority, "before motor")


func test_move_walk_jump_and_yaw() -> void:
	if not _setup():
		return
	_player.cam.yaw = 0.7
	Input.action_press(&"move_forward")
	Input.action_press(&"walk")
	_player.apply_intents()
	check(_player.motor.move.y < -0.9, "forward is -y: %s" % _player.motor.move)
	check(_player.motor.walk, "walk held")
	check_near(_player.motor.yaw, 0.7, 1e-6, "yaw from the view")
	Input.action_press(&"jump")
	_player.apply_intents()
	check(_player.motor.jump_held, "jump held")


func test_crouch_toggle_and_hold() -> void:
	if not _setup():
		return
	_tap(&"crouch")
	check(_player.motor.crouch, "crouch toggles on")
	_tap(&"crouch")
	check(not _player.motor.crouch, "and off")
	Input.action_press(&"crouch_hold")
	_player.apply_intents()
	check(_player.motor.crouch, "held")
	Input.action_release(&"crouch_hold")
	_player.apply_intents()
	check(not _player.motor.crouch, "released")
	Settings.set_value("controls", "toggle_crouch", true)
	_tap(&"crouch_hold")
	check(_player.motor.crouch, "hold key toggles with the setting")
	_tap(&"crouch_hold")
	check(not _player.motor.crouch, "and off again")


func test_sprint_hold_and_toggle() -> void:
	if not _setup():
		return
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	_player.apply_intents()
	check(_player.motor.sprint, "sprint held")
	Input.action_release(&"sprint")
	_player.apply_intents()
	check(not _player.motor.sprint, "released")
	Settings.set_value("controls", "toggle_sprint", true)
	_tap(&"sprint")
	check(_player.motor.sprint, "toggled on")
	Input.action_release(&"move_forward")
	_player.apply_intents()
	check(not _player.motor.sprint, "ends when the move input stops")
	Input.action_press(&"move_forward")
	_player.apply_intents()
	check(not _player.motor.sprint, "stays off until pressed again")


## A player freed before setup frees its placement node too; a set-up one
## has it as its only placement child.
func test_placement_is_freed_with_or_without_setup() -> void:
	var bare := Player.new()
	var placement := bare.placement
	bare.free()
	check(not is_instance_valid(placement), "freed without setup")
	if not _setup():
		return
	var n := _player.get_children().filter(func(c: Node) -> bool: return c is Placement).size()
	check_eq(n, 1, "one placement child after setup")
