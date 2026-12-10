extends TestCase
## Safe ground for Unstuck (10 §9): each condition rejects a sample on its
## own; steep terrain is found within the clear radius only; in the game a
## player on open ground gets a safe position, a ceiling or a shelter
## refuses it, and it survives the save.

const DIR := "user://tests/safe_saves"
const CFG := {
	"sample_s": 1.5,
	"max_slope_deg": 25.0,
	"head_m": 2.0,
	"steep_deg": 40.0,
	"steep_clear_m": 1.2,
	"cooldown_s": 20.0,
	"damage_wait_s": 4.0,
}
const GOOD := {
	"grounded": true,
	"depth_m": 0.0,
	"floor_normal": Vector3.UP,
	"head_clear": true,
	"outdoors": true,
	"in_structure": false,
	"steep_near": false,
}


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func _safe() -> SafeGround:
	var s := SafeGround.new()
	check(s.setup(CFG), ", ".join(s.errors))
	return s


func test_setup_needs_every_field() -> void:
	var s := SafeGround.new()
	check(not s.setup({"sample_s": 1.0}), "missing fields refused")
	check(not s.is_configured(), "not configured")
	check(not s.due(100.0), "never due unconfigured")


func test_samples_every_tick_until_found_then_every_interval() -> void:
	var s := _safe()
	check(s.due(0.0), "the first tick samples")
	check(s.due(0.1), "every tick while there is no safe position")
	s.consider(Vector3.ZERO, GOOD)
	check(not s.due(1.0), "then not before the interval")
	check(s.due(0.6), "after the interval")


func test_each_condition_rejects_alone() -> void:
	var s := _safe()
	check(s.accepts(GOOD), "all good")
	var flips := {
		"grounded": false,
		"depth_m": 0.3,
		"floor_normal": Vector3.ZERO,
		"head_clear": false,
		"outdoors": false,
		"in_structure": true,
		"steep_near": true,
	}
	for k: String in flips:
		var c := GOOD.duplicate()
		c[k] = flips[k]
		check(not s.accepts(c), "rejected by " + k)
	var c := GOOD.duplicate()
	c.floor_normal = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(24.0))
	check(s.accepts(c), "a slope below the limit")
	c.floor_normal = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(26.0))
	check(not s.accepts(c), "a slope above the limit")
	check(not s.consider(Vector3.ONE, c), "not kept")
	check(not s.has_pos(), "no position yet")
	check(s.consider(Vector3.ONE, GOOD), "kept")
	check_eq(s.pos, Vector3.ONE)


func test_steep_terrain_within_the_radius_only() -> void:
	var s := _safe()
	var flat := func(_x: float, _z: float) -> float: return 0.0
	check(not s.steep_near(flat, Vector3.ZERO), "flat")
	var gentle := func(x: float, _z: float) -> float: return x * tan(deg_to_rad(30.0))
	check(not s.steep_near(gentle, Vector3.ZERO), "a 30° plane")
	var cliff_at := func(edge: float) -> Callable:
		return func(x: float, _z: float) -> float: return maxf(0.0, x - edge) * 3.0
	check(s.steep_near(cliff_at.call(0.9), Vector3.ZERO), "a cliff inside the radius")
	check(not s.steep_near(cliff_at.call(2.0), Vector3.ZERO), "a cliff beyond it")


func test_game_keeps_and_saves_the_safe_position() -> void:
	await App.start_game("slot_1", true)
	var game := Game.current
	var p := game.player
	if p == null or not p.safe.is_configured():
		return
	for i in 30:  # the spawn settles onto the floor first
		await tree.physics_frame
		if p.safe.has_pos():
			break
	check(p.safe.has_pos(), "open ground at the start gives a safe position")
	check(p.safe.pos.distance_to(p.motor.global_position) < 0.5, "at the feet")
	var roof := _box(Vector3(3.0, 0.2, 3.0))
	# added and removed without a physics step: the motor never touches it
	roof.position = p.motor.global_position + Vector3.UP * (p.safe.head_m() * 0.6)
	game.add_child(roof)
	check(not p._sample_safe(), "a ceiling below the head room refuses")
	game.remove_child(roof)
	roof.free()
	check(p._sample_safe(), "head room again")
	var r := float(ContentDB.tuning("unstuck").steep_clear_m)
	var wall := _box(Vector3(2.0, 3.0, 2.0))  # a 3 m wall, its face 0.6 × the radius away
	wall.position = p.motor.global_position + Vector3(0.6 * r + 1.0, 1.5, 0.0)
	game.add_child(wall)
	check(not p._sample_safe(), "a wall within the clear radius refuses")
	game.remove_child(wall)
	wall.free()
	check(p._sample_safe(), "clear again")
	p.shelter_at = func(_at: Vector3) -> Array: return ["roof", 1.0]
	check(not p._sample_safe(), "under a shelter refuses")
	p.shelter_at = func(_at: Vector3) -> Array: return ["", 0.0]
	check(p._sample_safe(), "open again")
	var kept := p.safe.pos + Vector3(2.0, 0.0, -1.0)
	p.safe.pos = kept
	var saved: Dictionary = (game._save_players() as Array)[0]
	check(saved.has("safe_pos"), "saved")
	game._saved_player = saved
	game.spawn_player()
	check(game.player.safe.pos.distance_to(kept) < 0.01, "restored at spawn")


func _box(size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	return body


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
