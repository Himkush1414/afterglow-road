extends TestCase
## New-game appearance (11 §5, §9): the chosen look is saved with the new
## game and survives continue (T-11-2 without the opening); while the
## dressing room is shown, every 3D camera is the player's eye or a mirror
## camera (T-11-7).

const DIR := "user://tests/dressing_saves"


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func test_chosen_look_is_saved_with_the_new_game() -> void:
	var c: Variant = ContentDB.file_data("customization.json")
	if not check(c is Dictionary, "content has customization data"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var look := Appearance.randomised(c, rng)
	check_eq(await App.start_game("slot_1", true, look), OK)
	check_eq(Game.current.player_look, look, "the game holds the chosen look")
	await App.show_title()
	check_eq(await App.start_game("slot_1", false), OK)
	check_eq(Game.current.player_look, look, "saved and restored (T-11-2)")


func test_a_new_game_opens_the_room_only_when_the_look_shows() -> void:
	check(not DressingRoom.is_used({"dummy_colour": "#ffffff"}), "dummy on: no room")
	check_eq(DressingRoom.is_used({"dummy_colour": ""}), DressingRoom.can_open(), "dummy off")


func test_only_eye_and_mirror_cameras_in_the_dressing_room() -> void:
	if not DressingRoom.can_open():
		print("      (no body scenes in this content tree: room not built)")
		return
	App.pending_slot = "slot_2"
	check_eq(await App.show_scene(App.DRESSING_ROOM_SCENE), OK)
	var room := tree.current_scene as DressingRoom
	if not check(
		room != null and room.errors.is_empty(), "room built: %s" % ", ".join(room.errors)
	):
		return
	for f in 3:
		await tree.process_frame
	for cam: Camera3D in tree.root.find_children("*", "Camera3D", true, false):
		var mirror_cam := (
			cam.get_parent() is SubViewport and cam.get_parent().get_parent() is Mirror
		)
		check(cam == room.cam or mirror_cam, "camera %s is the eye or a mirror camera" % cam.name)
	check_eq(
		room.get_viewport().get_camera_3d(), room.cam, "the view renders from the eye (T-11-7)"
	)
	check(room.mirror.live, "the mirror is live")
	check_eq(room.screen.state, MirrorScreen.State.OPEN, "screen open")


## Opens the dressing room; null (after a note) when this content has no
## body scenes.
func _open_room() -> DressingRoom:
	if not DressingRoom.can_open():
		print("      (no body scenes in this content tree: room not built)")
		return null
	App.pending_slot = "slot_2"
	check_eq(await App.show_scene(App.DRESSING_ROOM_SCENE), OK)
	var room := tree.current_scene as DressingRoom
	if not check(room != null and room.errors.is_empty(), "room built"):
		return null
	return room


## True while `p` is inside the room's walls (the box the room builds).
func _inside(p: Vector3) -> bool:
	return absf(p.x) < 2.45 and p.z > -0.05 and p.z < 3.45 and p.y > 0.0 and p.y < 3.0


## Leaning in with the view turned toward a side wall must not carry the eye
## out of the room (owner report: it kept moving through the walls).
func test_leaning_with_the_view_turned_stays_in_the_room() -> void:
	var room := await _open_room()
	if room == null:
		return
	for yaw: float in [PI / 2.0, -PI / 2.0, PI]:
		room.screen.leaning = false
		room.cam.lean_m = 0.0
		room.cam.yaw = yaw
		room.screen.leaning = true
		var far := 0.0
		for f in 300:  # 5 s at 60 fps
			room._process(1.0 / 60.0)
			room.cam.update_view(1.0 / 60.0)
			far = maxf(far, room.cam.lean_m)
			if not _inside(room.cam.global_position):
				break
		check(
			_inside(room.cam.global_position),
			(
				"yaw %.2f: the eye stays in the room (%s, lean %.2f m)"
				% [yaw, room.cam.global_position, far]
			)
		)


## Facing the mirror, leaning in stops lean_eye_m in front of the glass.
func test_leaning_in_stops_in_front_of_the_glass() -> void:
	var room := await _open_room()
	if room == null:
		return
	room.cam.yaw = 0.0
	room.screen.leaning = true
	for f in 300:
		room._process(1.0 / 60.0)
		room.cam.update_view(1.0 / 60.0)
	var stop := float(ContentDB.tuning("mirror").get("lean_eye_m", 0.6))
	var d := room.mirror.distance_to_eye(room.cam.global_position)
	check(room.cam.lean_m > 0.1, "it leaned in (%.2f m)" % room.cam.lean_m)
	check(absf(d - stop) < 0.02, "stopped %.2f m from the glass (wanted %.2f)" % [d, stop])


## Moving the mouse (to reach the panel) does not turn the view away from
## the mirror.
func test_the_mouse_does_not_turn_the_view() -> void:
	var room := await _open_room()
	if room == null:
		return
	var m := InputEventMouseMotion.new()
	m.relative = Vector2(400.0, 120.0)
	m.position = Vector2(300.0, 300.0)
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	for f in 3:
		await tree.process_frame
	check_eq(room.cam.yaw, 0.0, "still facing the mirror")
	check_eq(room.cam.pitch, 0.0, "pitch unchanged")


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for sub in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(sub))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
