extends TestCase
## The player's vitals in play (13 §2, §3): each physics tick runs them on
## the clock's game minutes with the motor's sprint and gives their needs
## to stamina; falls and drowning cost health.

var _root: Node3D
var _player: Player
var _now := 0.0
var _cfg := {}


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_now = 600.0
	_cfg = ContentDB.tuning("vitals")


func after_each() -> void:
	_root.free()


## A player whose motor and stamina stand still, on a clock set by the
## test, with every need full.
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
	_player.cam.reads_input = false
	_player.clock_now = func() -> float: return _now
	var top := float(_cfg.max)
	for need in Vitals.NEEDS:
		_player.vitals.set(need, top)
	await tree.physics_frame
	return true


func test_physics_ticks_run_the_vitals_on_the_clock() -> void:
	if not await _ready_player():
		return
	var top := float(_cfg.max)
	await tree.physics_frame
	check_near(_player.vitals.hunger, top, 1e-6, "no time passed")
	_now += Vitals.GMIN_PER_GH
	await tree.physics_frame
	check_near(top - _player.vitals.hunger, float(_cfg.hunger_per_gh), 1e-4, "one game hour")


func test_sprinting_follows_the_motor() -> void:
	if not await _ready_player():
		return
	var top := float(_cfg.max)
	_player.motor.sprinting = true
	_now += Vitals.GMIN_PER_GH
	await tree.physics_frame
	var sprint := float(_cfg.hunger_per_gh) * float(_cfg.drain_sprinting_mult)
	check(_player.vitals.sprinting, "sprint flag taken from the motor")
	check_near(top - _player.vitals.hunger, sprint, 1e-4, "sprinting drain")


func test_stamina_gets_the_needs() -> void:
	if not await _ready_player():
		return
	var st := ContentDB.tuning("stamina")
	check_near(_player.stamina.regen_mult, 1.0, 1e-6, "comfortable: full regeneration")
	_player.vitals.hunger = float(st.low_hunger) - 1.0
	await tree.physics_frame
	check_near(_player.stamina.regen_mult, float(st.low_mult), 1e-6, "low hunger reaches stamina")


func test_falls_and_drowning_cost_health() -> void:
	if not await _ready_player():
		return
	var top := float(_cfg.max)
	_player.vitals.health = top
	_player.motor.landed.emit(12.0, 7.0)
	check_near(_player.vitals.health, top - 7.0, 1e-6, "fall damage")
	_player.stamina.drown_damage.emit(3.0)
	check_near(_player.vitals.health, top - 10.0, 1e-6, "drowning damage")


func test_a_drink_raises_thirst() -> void:
	if not await _ready_player():
		return
	var top := float(_cfg.max)
	_player.vitals.thirst = top / 2.0
	_player.drank.emit(10.0, 0.0)
	check_near(_player.vitals.thirst, top / 2.0 + 10.0, 1e-6, "thirst raised")
	_player.drank.emit(top, 1.0)
	check_near(_player.vitals.thirst, top, 1e-6, "drinking when full: capped")
