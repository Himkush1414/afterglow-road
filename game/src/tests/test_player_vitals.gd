extends TestCase
## The player's vitals in play (13 §2, §3): each physics tick runs them on
## the clock's game minutes with the motor's sprint and gives their needs
## to stamina; falls, drowning and a fire's core cost health.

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
	var ill := str(ContentDB.tuning("effects").illness)
	check(_player.effects.is_active(ill, 0.0), "a certain illness chance makes the player ill")
	check(_player.vitals.effects == _player.effects, "the vitals apply the player's effects")


## A fixed climate at the warmest hour, calm and dry, with `rain` on the
## player; returns the thermal tuning.
func _climate(rain := 0.0) -> Dictionary:
	var th := ContentDB.tuning("thermal")
	var env := {
		"hours": float(th.peak_hour),
		"weather_offset_c": 0.0,
		"height_m": 0.0,
		"wind_eff_ms": 0.0,
		"rain_on": rain,
	}
	_player.climate_at = func(_pos: Vector3) -> Dictionary: return env
	return th


func test_no_climate_source_no_warmth_or_wetness_change() -> void:
	if not await _ready_player():
		return
	var warmth := _player.vitals.warmth
	var wetness := _player.vitals.wetness
	_now += Vitals.GMIN_PER_GH
	await tree.physics_frame
	check_near(_player.vitals.warmth, warmth, 1e-6, "warmth kept")
	check_near(_player.vitals.wetness, wetness, 1e-6, "wetness kept")


func test_climate_garments_and_fire_reach_the_vitals() -> void:
	if not await _ready_player():
		return
	var th := _climate()
	var hat := (
		ItemDef
		. from_dict(
			{
				"id": "cap",
				"name_key": "item.cap",
				"category": "clothing",
				"stack": 1,
				"weight_kg": 0.2,
				"material": "cloth",
				"hold": "1h",
				"held_pose": "small_1h",
				"world_scene": "",
				"icon": "",
				"tool": null,
				"fuel": null,
				"effect": {"kind": "clothing", "slot": "head", "warmth_c": 3, "wet_gain_mult": 1},
				"place": null,
			}
		)
	)
	_player.equipment.equip(ItemStack.of(hat))
	_player.fire_at = func(_pos: Vector3, _enclosure: float) -> Array:
		return [5.0, float(th.dry_gmin) / 2.0, 0.0]
	await tree.physics_frame
	var c := _player.vitals.climate
	check(c != null, "conditions handed over")
	check_near(c.garment_c, 3.0, 1e-6, "worn garments")
	check_near(c.fire_c, 5.0, 1e-6, "fire bonus")
	check_near(_player.vitals.dry_mult, 2.0, 1e-6, "drying multiplier")
	var warmth := _player.vitals.warmth
	var rate := _player.thermal.warmth_rate(_player.thermal.felt_c(c), _player.vitals.cold_mult)
	_now += float(_cfg.step_gmin)  # one sub-step
	await tree.physics_frame
	var gh := float(_cfg.step_gmin) / Vitals.GMIN_PER_GH
	var want := clampf(warmth + rate * gh, 0.0, float(_cfg.max))
	check_near(_player.vitals.warmth, want, 1e-4, "warmth by the felt temperature")


func test_rain_on_the_player_wets() -> void:
	if not await _ready_player():
		return
	var th := _climate(1.0)
	_player.vitals.wetness = 0.0
	await tree.physics_frame
	_now += float(th.rain_soak_gmin) / 2.0
	await tree.physics_frame
	check_near(_player.vitals.wetness, 0.5, 1e-3, "half soaked")


func test_a_fire_core_burns_by_real_time() -> void:
	if not await _ready_player():
		return
	var seen := []
	_player.shelter_at = func(_pos: Vector3) -> Array: return ["", 0.8]
	_player.fire_at = func(_pos: Vector3, enclosure: float) -> Array:
		seen.append(enclosure)
		return [0.0, 0.0, 6.0]
	var health := _player.vitals.health
	var hurts := _player.vitals.hurts
	var ticks := 30
	for i in ticks:
		await tree.physics_frame
	var lost := 6.0 * ticks / float(Engine.physics_ticks_per_second)
	check_near(_player.vitals.health, health - lost, 6.0 / 60.0 + 1e-4, "6 HP/s for half a second")
	check(_player.vitals.hurts > hurts, "counts as damage")
	check(not seen.is_empty() and is_equal_approx(float(seen[-1]), 0.8), "the enclosure is passed")
	_player.fire_at = func(_pos: Vector3, _enclosure: float) -> Array: return [0.0, 0.0, 0.0]
	health = _player.vitals.health
	await tree.physics_frame
	check_near(_player.vitals.health, health, 1e-6, "out of the core: no burn")
