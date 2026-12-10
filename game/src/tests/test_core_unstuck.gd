extends TestCase
## T-27-7 (public part): from a pit built around the player, Unstuck puts the
## player back on the last safe ground within 30 m and drops what is carried
## at the old place; a second use within the cooldown is refused, and so is
## a use right after damage. The sealed timber room follows with structures.

const DIR := "user://tests/unstuck_saves"
const PIT_OFFSET := Vector3(8.0, 0.0, 0.0)


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


## A 3 m pit: four walls leaning out at 60° around `at`, the floor between
## them about 1.2 m wide.
func _pit(parent: Node, at: Vector3) -> void:
	for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var wall := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.3, 3.5, 4.0)
		shape.shape = box
		wall.add_child(shape)
		var lean := Basis(Vector3.UP, Vector3.RIGHT.signed_angle_to(d, Vector3.UP))
		lean = lean * Basis(Vector3.FORWARD, deg_to_rad(30.0))
		wall.transform = Transform3D(lean, at + d * 1.5 + Vector3.UP * 1.3)
		parent.add_child(wall)


func test_unstuck_from_a_pit() -> void:  # T-27-7
	await App.start_game("slot_1", true)
	var game := Game.current
	var p := game.player
	if p == null or not p.safe.is_configured():
		return
	for i in 30:
		await tree.physics_frame
		if p.safe.has_pos():
			break
	check(p.safe.has_pos(), "a safe position at the start")
	var safe := p.safe.pos
	var pit := safe + PIT_OFFSET
	pit.y = game.world.height_at(pit.x, pit.z) + 0.05
	_pit(game, pit)
	p.motor.global_position = pit
	p.motor.reset_physics_interpolation()
	var item: ItemDef = ContentDB.item(StringName(ContentDB.ids("items")[0]))
	p.hold_stack(ItemStack.of(item), -1)  # carried from the world
	var ticks := int(
		ceil(float(ContentDB.tuning("unstuck").sample_s) * Engine.physics_ticks_per_second)
	)
	for i in ticks + 10:
		await tree.physics_frame
	check(p.safe.pos.distance_to(safe) < 0.01, "the pit floor is not safe ground")
	p.since_damage_s = 1e9
	var in_pit := p.motor.global_position
	check_eq(game.unstuck(), "pause.unstuck.done", "unstuck")
	check(p.motor.global_position.distance_to(safe) < 0.01, "on the safe position")
	check(p.motor.global_position.distance_to(in_pit) < 30.0, "within 30 m")
	check(p.held_stack == null, "the carried item left the hands")
	var dropped := game.find_children("*", "", true, false).filter(
		func(n: Node) -> bool: return n is WorldItem and (n as WorldItem).stack.def == item
	)
	check(
		dropped.any(func(w: WorldItem) -> bool: return w.global_position.distance_to(in_pit) < 3.0),
		"dropped where the player was"
	)
	check_eq(game.unstuck(), "pause.unstuck.wait", "a second use within the cooldown")
	p.since_unstuck_s = 1e9
	p.since_damage_s = 0.0
	check_eq(game.unstuck(), "pause.unstuck.no", "refused right after damage")
	p.since_damage_s = 1e9
	p.safe.pos = Vector3.INF
	check_eq(game.unstuck(), "pause.unstuck.no", "refused without a safe position")


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
