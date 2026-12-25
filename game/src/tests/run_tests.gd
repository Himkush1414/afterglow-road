extends SceneTree
## Headless test runner (decision D-14).
##   godot --headless -s res://src/tests/run_tests.gd [-- --filter <text>]
##       [--only <text>] [--skip <text>] [--shard <i>/<n>]
## Runs every test_*.gd under res://src/tests/ and, when present,
## res://content/tests/. Prints one line per test and exits 1 on failure.
## --only and --skip keep or leave out the test files whose path contains the
## text, without loading the others (--filter also matches test names).
## --shard runs every n-th test file from the i-th (0-based), so n runs with
## i = 0 .. n-1 cover each file once. The files in SLOW are dealt out first.

const ROOTS: PackedStringArray = ["res://src/tests", "res://content/tests"]
const GAME_SCENE := "res://scenes/game.tscn"
## The files that take longest, slowest first (2026-12: 8 to 43 s each).
const SLOW: PackedStringArray = [
	"terrain_lod",
	"sky_weather",
	"debug_console",
	"falling_tree",
	"core_game",
	"region_content",
	"tree_cutting",
	"ui_state",
	"terrain_collision",
	"core_lifecycle",
	"fire_walkthrough",
	"water",
]

var _errors := ErrorCatcher.new()


## Collects engine and script errors so a test that errors cannot pass.
class ErrorCatcher:
	extends Logger
	var _lock := Mutex.new()
	var _seen: PackedStringArray = []

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var text := rationale if rationale != "" else code
		_lock.lock()
		_seen.append("%s (%s:%d in %s)" % [text, file.get_file(), line, function])
		_lock.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func take() -> PackedStringArray:
		_lock.lock()
		var out := _seen.duplicate()
		_seen.clear()
		_lock.unlock()
		return out


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.add_logger(_errors)
	var filter := _arg_value("--filter")
	var files := PackedStringArray()
	for root in ROOTS:
		if DirAccess.dir_exists_absolute(root):
			_collect(root, files)
	files.sort()
	files = _selected(files)
	var passed := 0
	var failed := 0
	var started := Time.get_ticks_msec()
	for path in files:
		var script: Script = load(path)
		if script == null or not script.can_instantiate():
			print("FAIL  %s (script did not load)" % path)
			failed += 1
			continue
		for method in script.get_script_method_list():
			var name: String = method["name"]
			if (
				not name.begins_with("test_")
				or (filter != "" and not (path + ":" + name).contains(filter))
			):
				continue
			var case: TestCase = script.new()
			case.tree = self
			var t0 := Time.get_ticks_usec()
			_errors.take()
			# Hooks may await (scene changes); each finishes before the next step.
			await Callable(case, "before_each").call()
			await Callable(case, name).call()
			await Callable(case, "after_each").call()
			case.settle_engine_errors(_errors.take())
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			var label := "%s:%s" % [path.get_file().get_basename(), name]
			if case.failures.is_empty():
				passed += 1
				print("PASS  %s (%.1f ms)" % [label, ms])
			else:
				failed += 1
				print("FAIL  %s" % label)
				for f in case.failures:
					print("      - " + f)
		await _leave_game()
	var total_s := (Time.get_ticks_msec() - started) / 1000.0
	print("tests: %d passed, %d failed, %.1f s" % [passed, failed, total_s])
	# Let work the last tests started (loading screen, threaded loads) end,
	# so the engine does not report it as leaked at exit.
	var loading: CanvasLayer = root.get_node("App").get("loading")
	for i in 300:
		if not loading.visible:
			break
		await process_frame
	quit(1 if failed > 0 or passed == 0 else 0)


## A game that a file's tests started and left running would answer to the
## input of the tests after it: back to the title.
func _leave_game() -> void:
	if current_scene == null or current_scene.scene_file_path != GAME_SCENE:
		return
	await root.get_node("App").call("show_title")


func _collect(dir: String, out: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.begins_with("test_") and file.ends_with(".gd") and file != "test_case.gd":
			out.append(dir.path_join(file))


## The files left by --only, --skip and --shard.
func _selected(files: PackedStringArray) -> PackedStringArray:
	var only := _arg_value("--only")
	var skip := _arg_value("--skip")
	var kept := PackedStringArray()
	for f in files:
		if (only == "" or f.contains(only)) and (skip == "" or not f.contains(skip)):
			kept.append(f)
	var shard := _arg_value("--shard").split("/")
	if shard.size() != 2:
		return kept
	kept = _slow_first(kept)
	var out := PackedStringArray()
	for i in range(int(shard[0]), kept.size(), maxi(1, int(shard[1]))):
		out.append(kept[i])
	return out


## `files` with the slowest in front, so that each shard gets one of them.
func _slow_first(files: PackedStringArray) -> PackedStringArray:
	var first := PackedStringArray()
	var rest := files.duplicate()
	for name in SLOW:
		for f in files:
			if f.get_file() == "test_%s.gd" % name:
				first.append(f)
				rest.remove_at(rest.find(f))
	first.append_array(rest)
	return first


func _arg_value(key: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""
