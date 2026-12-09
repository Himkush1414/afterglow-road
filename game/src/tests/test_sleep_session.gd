extends TestCase
## The sleep session (13 §6): refusal, the clock at the sleep multiplier,
## asleep vitals, a still player, waking at the end or early.

var _root: Node3D
var _player: Player
var _clock: GameClock
var _s: SleepSession
var _woke: Array = []


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_clock = GameClock.new()
	_clock.configure(ContentDB.tuning("clock"))
	_s = SleepSession.new()
	check(_s.setup(ContentDB.tuning("sleep")), ", ".join(_s.rules.errors))
	_s.woke.connect(func(r: String) -> void: _woke.append(r))
	_woke.clear()


func after_each() -> void:
	_root.free()
	_clock.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.stamina.process_mode = Node.PROCESS_MODE_DISABLED
	_player.clock_now = func() -> float: return _clock.now_gmin
	_player.reads_input = true
	for need in Vitals.NEEDS:
		_player.vitals.set(need, 100.0)
	_player.vitals.rest = 0.0
	_player.vitals.health = 100.0
	_clock.now_gmin = float(ContentDB.tuning("sleep").night_from_h) * 60.0 + 30.0
	await tree.physics_frame
	return true


func test_refused_right_after_damage() -> void:
	if not await _ready_player():
		return
	_player.vitals.hurt(1.0)
	await tree.physics_frame
	check(_player.since_damage_s < 0.5, "damage just now")
	check_eq(_s.begin(_player, _clock, "", 1.0, 60.0), "damage", "refused")
	check(not _s.active and not _player.vitals.asleep, "awake")


func test_sleeps_to_the_end_at_the_sleep_speed() -> void:
	if not await _ready_player():
		return
	var cfg := ContentDB.tuning("sleep")
	_player.motor.move = Vector2(0.0, -1.0)
	check_eq(_s.begin(_player, _clock, "", 1.0, 60.0), "", "asleep")
	check(_s.active and _player.vitals.asleep, "sleeping")
	check_near(_player.vitals.sleep_quality, float(cfg.quality_enclosed), 1e-6, "quality")
	check_near(_clock.time_scale, float(cfg.time_mult), 1e-6, "clock at the sleep speed")
	check(not _player.reads_input and _player.motor.move == Vector2.ZERO, "still")
	check_eq(_s.begin(_player, _clock, "", 1.0, 60.0), "asleep", "no second sleep")
	_clock.advance(_s.rules.real_s(30.0, _clock.gmin_real_s()))
	await tree.physics_frame
	_s.tick()
	check(_s.active, "half way")
	check(_player.vitals.rest > 0.0, "rest rising")
	_clock.advance(_s.rules.real_s(31.0, _clock.gmin_real_s()))
	await tree.physics_frame
	_s.tick()
	check_eq(_woke, [""], "woke at the end")
	check(not _player.vitals.asleep and _player.reads_input, "awake again")
	check_near(_clock.time_scale, 1.0, 1e-6, "clock back to normal")


func test_damage_and_cold_wake_early() -> void:
	if not await _ready_player():
		return
	check_eq(_s.begin(_player, _clock, "", 1.0, 600.0), "")
	_player.vitals.hurt(1.0)
	_s.tick()
	check_eq(_woke, ["damage"], "damage wakes")
	var grace := float(ContentDB.tuning("sleep").damage_grace_s)
	for i in int(grace * 60.0 * 3.0):  # physics frames, not wall time
		if _player.since_damage_s > grace:
			break
		await tree.physics_frame
	check_eq(_s.begin(_player, _clock, "", 1.0, 600.0), "", "asleep again after the grace")
	var below: Dictionary = ContentDB.tuning("sleep").wake_below
	var need: String = below.keys()[0]
	_player.vitals.set(need, float(below[need]) - 1.0)
	_s.tick()
	check_eq(_woke, ["damage", need], "a low need wakes")
