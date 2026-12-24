extends TestCase
## Step sounds (19 §2.5): the event of the ground, water and floors, and how
## loud a step is.

const CFG := {
	"events": {"grass_meadow": "foot_grass", "rock": "foot_rock"},
	"way": "foot_dirt",
	"wood": "foot_wood",
	"water": "foot_water",
	"water_m": 0.04,
	"swim": "water_swim",
	"swim_s": 1.0,
	"splash": "water_splash",
	"land": "body_land",
	"land_ms": 3.5,
	"db": [[1.0, -8], [3.0, 0], [6.0, 3]],
	"crouch_db": -6
}

var _motor: PlayerMotor
var _steps: StepSounds


func before_each() -> void:
	_motor = PlayerMotor.new()
	tree.root.add_child(_motor)
	_motor.set_physics_process(false)
	_motor.global_position = Vector3(800, 60, 800)
	_steps = StepSounds.new()
	check(_steps.setup(CFG, _motor))


func after_each() -> void:
	_motor.free()


func test_ground_way_and_water() -> void:
	_steps.layer_at = func(_pos: Vector3) -> StringName: return &"rock"
	check_eq(_steps.event_here(), &"foot_rock")
	_steps.layer_at = func(_pos: Vector3) -> StringName: return &""
	check_eq(_steps.event_here(), &"foot_dirt", "a way")
	_motor.depth_m = 0.1
	check_eq(_steps.event_here(), &"foot_water")


func test_a_built_floor() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1 << 2
	var c := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 0.1, 2)
	c.shape = box
	floor_body.add_child(c)
	tree.root.add_child(floor_body)
	floor_body.global_position = _motor.global_position - Vector3.UP * 0.06
	await tree.physics_frame
	await tree.physics_frame
	check_eq(_steps.event_here(), &"foot_wood")
	floor_body.free()


func test_louder_when_faster_and_softer_when_low() -> void:
	check_near(_steps.loudness(0.5, false), -8.0, 1e-5)
	check_near(_steps.loudness(2.0, false), -4.0, 1e-5)
	check_near(_steps.loudness(9.0, false), 3.0, 1e-5)
	check_near(_steps.loudness(2.0, true), -10.0, 1e-5)


func test_every_name_is_an_event() -> void:
	var cfg: Dictionary = ContentDB.tuning("audio").get("steps", {})
	if cfg.is_empty():
		return
	var names: Array = (cfg.events as Dictionary).values()
	names.append_array([cfg.way, cfg.wood, cfg.water, cfg.swim, cfg.splash, cfg.land])
	for id: String in names:
		check(Audio.has(StringName(id)), id)
