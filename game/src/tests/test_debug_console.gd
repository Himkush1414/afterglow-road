extends TestCase
## Debug console: present in dev builds, opens by intent, runs commands.

const DIR := "user://tests/console_saves"

var _c: DebugConsole


func before_each() -> void:
	SaveGame.saves_dir = DIR
	await App.start_game("slot_1", true)
	_c = Game.current.get_node("UI/DebugConsole")


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	for f in DirAccess.get_files_at(DIR + "/slot_1"):
		DirAccess.remove_absolute(DIR + "/slot_1/" + f)


func test_console_opens_by_intent_in_dev_builds() -> void:
	check(App.is_dev(), "tests run as a dev build")
	check(not _c.visible, "hidden at start")
	InputRouter.intent.emit(&"console", &"press")
	check(_c.visible, "open")
	InputRouter.intent.emit(&"console", &"press")
	check(not _c.visible, "closed")


func test_time_command_sets_the_clock_on_the_same_day() -> void:
	var clock := Game.clock_of()
	clock.set_now(2 * 1440.0 + 100.0)
	check_eq(_c.run("time 13:05"), "time set to day 3, 13:05")
	check_eq([clock.day(), clock.hour, clock.minute()], [3, 13, 5])
	for bad: String in ["time", "time 24:00", "time 7:60", "time ab:cd", "time 1:2:3"]:
		check_eq(_c.run(bad), "usage: time <hh:mm>", bad)
	check_eq([clock.hour, clock.minute()], [13, 5], "bad input changes nothing")


func test_other_commands_and_registry() -> void:
	check_eq(_c.run("nope 1"), "unknown command 'nope' (help lists them)")
	check_eq(_c.run("   "), "")
	check(_c.run("help").contains("time <hh:mm>"), "help lists usages")
	check(not _c.register("time", func(_a: PackedStringArray) -> String: return "", "x"), "taken")
	check(
		_c.register("echo", func(a: PackedStringArray) -> String: return " ".join(a), "echo"), "new"
	)
	check_eq(_c.run("echo a  b"), "a b", "words split on spaces")
	Game.clock_of().set_now(3000.0)
	check_eq(_c.run("save"), "saved slot_1")
	check_eq(int(SaveGame.read_meta("slot_1").day), 3, "save wrote the current state")
	check_eq(_c.run("load"), "loading slot_1")
	await App.scene_shown
	await tree.process_frame
	check_near(Game.clock_of().now_gmin, 3000.0, 1.0, "load restored the save")


func test_vitals_command_sets_one_value_clamped() -> void:
	var p := Game.current.player
	if p == null:
		check(true, "skipped: content has no body scenes")
		return
	var top := float(ContentDB.tuning("vitals").max)
	check_eq(_c.run("vitals thirst 12.5"), "thirst set to 12.50")
	check_near(p.vitals.thirst, 12.5, 1e-6, "thirst set")
	check_eq(_c.run("vitals wetness 3"), "wetness set to 1.00", "clamped to 0..1")
	check_eq(_c.run("vitals health %s" % (top * 2.0)), "health set to %.2f" % top, "clamped")
	check_eq(_c.run("vitals stamina -5"), "stamina set to 0.00", "stamina clamped")
	var before := p.vitals.to_save()
	for bad: String in ["vitals", "vitals thirst", "vitals mood 5", "vitals thirst x"]:
		check(_c.run(bad).begins_with("usage: vitals <health|"), bad)
	check_eq(p.vitals.to_save(), before, "bad input changes nothing")


func test_perf_command_toggles_the_overlay() -> void:
	var perf: PerfOverlay = Game.current.get_node("UI/PerfOverlay")
	check(not perf.visible, "hidden at start")
	check_eq(_c.run("perf"), "perf overlay on")
	check(perf.visible, "shown")
	for key: String in ["fps", "frame", "draw calls", "primitives", "video", "static", "pipelines"]:
		check(perf.text.contains(key), "shows %s" % key)
	PerfOverlay.record("probe", 1.25)
	# not a timer: one long frame can end a timer before the refresh
	var until := Time.get_ticks_msec() + 10000
	while not perf.text.contains("probe 1.25 ms") and Time.get_ticks_msec() < until:
		await tree.process_frame
	check(perf.text.contains("probe 1.25 ms"), "per-system time shown after a refresh")
	PerfOverlay.system_ms.erase("probe")
	check_eq(_c.run("perf"), "perf overlay off")
	check(not perf.visible, "hidden again")


func test_pipeline_monitors_are_counted_and_shown() -> void:
	var counts := PerfOverlay.pipeline_counts()
	check_eq(counts.keys(), ["canvas", "mesh", "surface", "draw", "specialization"])
	var overlay := PerfOverlay.new()
	var text := overlay.stats_text()
	overlay.free()
	for name: String in counts:
		var live := int(Performance.get_monitor(PerfOverlay.PIPELINES[name]))
		check(counts[name] >= 0 and counts[name] <= live, "%s matches the monitor" % name)
		check(text.contains("%s " % name), "%s shown" % name)


func test_give_command_fills_the_inventory_then_the_ground() -> void:
	var p := Game.current.player
	if p == null:
		check(true, "skipped: content has no body scenes")
		return
	var tool_id := ""
	var heap_id := ""
	for id: String in ContentDB.ids("items"):
		var d := ContentDB.item(StringName(id))
		if tool_id == "" and d.tool != null and not p.is_carry_item(d):
			tool_id = id
		if heap_id == "" and d.stack > 1 and not p.is_carry_item(d):
			heap_id = id
	if not check(tool_id != "" and heap_id != "", "content has a tool and a stackable item"):
		return
	var had := p.inventory.count_of(StringName(tool_id))
	check_eq(_c.run("give " + tool_id), "gave 1 " + tool_id)
	check_eq(p.inventory.count_of(StringName(tool_id)), had + 1, "in the inventory")
	var before := p.inventory.count_of(StringName(heap_id))
	var out := _c.run("give %s 999" % heap_id)
	check(out.begins_with("gave 999 " + heap_id), out)
	var stored := p.inventory.count_of(StringName(heap_id)) - before
	var held := (
		p.held_stack.n if p.held_stack != null and p.held_stack.def.id == StringName(heap_id) else 0
	)
	if out.ends_with("on the ground)"):
		var ground := int(out.get_slice("(", 1).get_slice(" ", 0))
		check_eq(stored + held + ground, 999, "every unit is somewhere")
	else:
		check_eq(stored + held, 999, "all stored or held")
	var snapshot := p.inventory.count_of(StringName(tool_id))
	check_eq(_c.run("give nothing_like_this"), "unknown item 'nothing_like_this'")
	for bad: String in [
		"give", "give %s 0" % tool_id, "give %s 1000" % tool_id, "give %s x" % tool_id, "give a 1 2"
	]:
		check_eq(_c.run(bad), "usage: give <item> [n]", bad)
	check_eq(p.inventory.count_of(StringName(tool_id)), snapshot, "bad input changes nothing")


func _console_key(pressed: bool) -> void:
	var k := InputEventKey.new()
	k.physical_keycode = KEY_QUOTELEFT
	k.keycode = KEY_QUOTELEFT
	k.unicode = 96  # the backtick character
	k.pressed = pressed
	Input.parse_input_event(k)
	Input.flush_buffered_events()
	await tree.process_frame


## Real key events: the console key opens the console without typing
## itself into the line, and closes it the same way.
func test_the_console_key_does_not_type_itself() -> void:
	await _console_key(true)
	await _console_key(false)
	check(_c.visible, "open")
	check_eq(_c.line.text, "", "the line stays empty")
	await _console_key(true)
	await _console_key(false)
	check(not _c.visible, "closed")
	check_eq(_c.line.text, "", "nothing typed on closing")
