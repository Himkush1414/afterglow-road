extends TestCase
## Animals (14 §8): when they are about, where they appear, how they notice,
## run, are hurt and skinned, and the body built from numbers.

const LOOK := {
	"middle": [0, 0.7],
	"box": [0.3, 0.9, 1.1],
	"back": "#806040",
	"belly": "#c0a080",
	"leg": "#604030",
	"body": [[-0.5, 0.7, 0.05, 0.05], [0.0, 0.7, 0.15, 0.17], [0.4, 0.7, 0.05, 0.05]],
	"neck":
	[[0.3, 0.75, 0.1, 0.1], [0.4, 0.9, 0.06, 0.08], [0.5, 1.0, 0.05, 0.06], [0.7, 1.0, 0.03, 0.03]],
	"skull": 2,
	"front":
	{"x": 0.08, "joint": 1, "rings": [[0.3, 0.7, 0.08], [0.3, 0.35, 0.03], [0.3, 0.0, 0.02]]},
	"hind":
	{"x": 0.08, "joint": 1, "rings": [[-0.4, 0.7, 0.1], [-0.45, 0.35, 0.03], [-0.4, 0.0, 0.02]]},
	"ears": {"at": [0.5, 1.05, 0.04], "way": [0, 1, 0.5], "length_m": 0.1, "width_m": 0.03},
	"eyes": {"at": [0.6, 1.02, 0.04], "radius_m": 0.01},
	"tail":
	{"at": [-0.5, 0.7], "way": [-1, -1], "length_m": 0.1, "radius_m": 0.02, "colour": "#ffffff"},
	"gait":
	{
		"full_ms": 4.0,
		"stride_m": 1.0,
		"run_stride_m": 3.0,
		"walk_deg": 24.0,
		"run_deg": 45.0,
		"walk_bend_deg": 40.0,
		"run_bend_deg": 70.0,
		"bounce_m": 0.1,
		"pitch_deg": 6.0,
		"graze_neck_deg": 100.0,
		"graze_head_deg": 20.0
	}
}

var _made: Array[Node] = []


func after_each() -> void:
	for n: Variant in _made:
		if is_instance_valid(n):
			(n as Node).free()
	_made.clear()


func _def() -> AnimalDef:
	var d := AnimalDef.new()
	d.id = &"doe"
	d.hp = 40
	d.walk_ms = 1.0
	d.flee_ms = 10.0
	d.sense_m = 30.0
	d.max_active_desktop = 3
	d.active_hours.assign([Vector2i(4, 10), Vector2i(21, 3)])
	return d


func _animal() -> Animal:
	var a := Animal.new()
	a.setup(_def(), LOOK, 7)
	tree.root.add_child(a)
	_made.append(a)
	return a


func test_hours_wrap_past_midnight() -> void:
	var d := _def()
	for h: float in [5.0, 9.9, 22.0, 1.0]:
		check(Animals.is_about(d, h), "about at %s" % h)
	for h: float in [10.0, 15.0, 3.0]:
		check(not Animals.is_about(d, h), "away at %s" % h)


func test_the_body_stands_on_its_feet() -> void:
	var b := AnimalBody.new()
	b.setup(LOOK)
	tree.root.add_child(b)
	_made.append(b)
	var m := b.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var box := m.mesh.get_aabb()
	check(absf(box.position.y) < 0.05, "feet at the ground: %s" % box.position.y)
	check(box.position.z < -0.69 and box.end.z > 0.49, "it faces -Z: %s" % box)
	check_eq(m.mesh.get_surface_count(), 1, "one draw")


func test_feet_keep_pace_with_the_ground() -> void:
	var b := AnimalBody.new()
	b.setup(LOOK)
	tree.root.add_child(b)
	_made.append(b)
	for i in 60:
		b.move(1.0 / 60.0, 1.0, 5.0)
	check(absf(b._phase - 1.0) < 0.02 or b._phase < 0.02, "a metre is one stride: %s" % b._phase)


func test_a_near_noise_scares_a_far_one_alerts() -> void:
	var a := _animal()
	a.notice(Vector3(0, 0, 25), 0.2)
	check_eq(a.state, Animal.State.ALERT, "it looks up")
	a.notice(Vector3(0, 0, 5), 0.8)
	check_eq(a.state, Animal.State.FLEE, "it runs")


func test_it_runs_away_and_tells_its_group() -> void:
	var a := _animal()
	var b := _animal()
	a.alarmed.connect(b.scare)
	b.alarmed.connect(a.scare)
	a.scare(Vector3(0, 0, 5))
	check_eq(b.state, Animal.State.FLEE, "both run")
	for i in 60:
		await tree.physics_frame
	check(a.global_position.distance_to(Vector3(0, 0, 5)) > 8.0, "away: %s" % a.global_position)


func test_hurt_ones_are_slower_and_dead_ones_are_skinned() -> void:
	var a := _animal()
	a.hurt(20.0, Vector3(0, 0, 5))
	check(a.goal_speed() < 9.0 and a.goal_speed() > 4.0, "half: %s" % a.goal_speed())
	check(not a.interactable.enabled, "nothing to take yet")
	a.take_impact(30.0, null)
	check_eq(a.state, Animal.State.DEAD, "dead")
	check(a.interactable.enabled, "a carcass")
	var got := [0]
	a.skinned.connect(func() -> void: got[0] += 1)
	a.gather()
	a.gather()
	check_eq(got[0], 1, "once")


func test_blades_hurt_and_empty_hands_do_not() -> void:
	var use := ToolUse.new()
	check(use.setup(ContentDB.tuning("gathering")), ", ".join(use.errors))
	check_eq(use.power(null, ToolUse.HUNT, 0), 0.0, "hands")
	var spear := ItemDef.new()
	spear.tool = ItemDef.Tool.new()
	spear.tool.power = 12.0
	check_eq(use.power(spear, ToolUse.HUNT, 0), 12.0, "a tool with its power")
