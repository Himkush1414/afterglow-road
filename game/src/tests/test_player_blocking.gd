extends TestCase
## The real player in a running game is stopped by solid world objects
## (05 §6 physics layers): it walks at a forest tree trunk from 3 m away
## and must end at the trunk, not past it.

const DIR := "user://tests/blocking_saves"
## Trunks thinner than this (saplings) are not used as the target, metres.
const MIN_TRUNK_R_M := 0.1
## Allowed overlap at contact (collision margins), metres.
const CONTACT_SLACK_M := 0.08
## Height above the ground at which body and trunk meet, metres.
const BODY_MIDDLE_M := 0.9
## A trunk whose axis points up at least this much is standing.
const STANDING_UP_Y := 0.7
## A trunk is measured with this many rays from this far away, metres.
const RAYS := 16
const RAY_M := 8.0


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


## Walks `p` forward (its current heading) for `seconds` at jogging input;
## returns the closest horizontal distance to `target` on the way. (Against a
## round trunk the body slides around it, so the end point says nothing.)
func _closest_on_walk(p: Player, target: Vector3, seconds: float) -> float:
	p.motor.move = Vector2(0.0, -1.0)
	var closest := INF
	for i in int(seconds * Engine.physics_ticks_per_second):
		await tree.physics_frame
		var at := p.motor.global_position
		closest = minf(closest, Vector2(at.x - target.x, at.z - target.z).length())
	p.motor.move = Vector2.ZERO
	return closest


func test_the_player_cannot_walk_through_a_tree_trunk() -> void:
	await App.start_game("slot_1", true)
	var g := Game.current
	if g.player == null or g.trunk_colliders == null:
		check(true, "skipped: content has no body scenes")
		return
	var motor := g.player.motor
	# The rays below meet a collider once the physics has seen it at its place.
	for i in 3:
		await tree.physics_frame
	var trunk: StaticBody3D = null
	for b: StaticBody3D in g.trunk_colliders.colliders_of(motor):
		if b.global_basis.y.y < STANDING_UP_Y:
			continue  # a fallen log: the player may step over it
		if _reach(b, _middle(g, b)).x < MIN_TRUNK_R_M:
			continue
		var d := b.global_position.distance_to(motor.global_position)
		if trunk == null or d < trunk.global_position.distance_to(motor.global_position):
			trunk = b
	if not check(trunk != null, "a trunk collider near the start"):
		return
	var t := _middle(g, trunk)
	var r := _reach(trunk, t)
	var from := t + Vector3(r.y + 3.0, 0.0, 0.0)
	from.y = g.world.height_at(from.x, from.z) + 0.2
	g.player.reads_input = false
	g.player.cam.yaw = PI / 2.0  # face -x, toward the trunk; the camera drives the motor yaw
	motor.move = Vector2.ZERO
	await tree.physics_frame
	await tree.physics_frame
	motor.global_position = from
	motor.velocity = Vector3.ZERO
	await tree.physics_frame
	g.trunk_colliders.update(motor)
	var d := await _closest_on_walk(g.player, t, 3.0)
	r += Vector2.ONE * float(ContentDB.tuning("movement").capsule_radius_m)
	check(d >= r.x - CONTACT_SLACK_M, "never inside the trunk (%.2f m, contact %.2f m)" % [d, r.x])
	check(d <= r.y + 0.3, "walked up to it (%.2f m)" % d)


## Where the axis of a trunk is at the height of the body (a trunk can lean).
func _middle(g: Game, trunk: StaticBody3D) -> Vector3:
	var t := trunk.global_position
	var up := trunk.global_basis.y
	return t + up * ((g.world.height_at(t.x, t.z) + BODY_MIDDLE_M - t.y) / up.y)


## The least and the greatest distance of the surface of a trunk from `t`, on
## the level of `t`, whatever its shape is; (0, 0) when no ray meets it.
func _reach(trunk: StaticBody3D, t: Vector3) -> Vector2:
	var space := trunk.get_world_3d().direct_space_state
	var reach := Vector2(INF, 0.0)
	for i in RAYS:
		var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / RAYS)
		var query := PhysicsRayQueryParameters3D.create(t + out * RAY_M, t, trunk.collision_layer)
		var hit := space.intersect_ray(query)
		while not hit.is_empty() and hit.collider != trunk:
			query.exclude = query.exclude + [hit.rid]
			hit = space.intersect_ray(query)
		if hit.is_empty():
			return Vector2.ZERO
		var d := t.distance_to(hit.position)
		reach = Vector2(minf(reach.x, d), maxf(reach.y, d))
	return reach


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
