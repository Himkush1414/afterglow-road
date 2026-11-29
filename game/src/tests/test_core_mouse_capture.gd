extends TestCase
## Mouse capture rule (Q-147): captured only with a player, unpaused, the
## window focused and a device other than touch; the game holds the node.


func test_rule() -> void:
	check(MouseCapture.wants_capture(true, false, true, false), "playing: captured")
	check(not MouseCapture.wants_capture(false, false, true, false), "no player")
	check(not MouseCapture.wants_capture(true, true, true, false), "paused")
	check(not MouseCapture.wants_capture(true, false, false, false), "window not focused")
	check(not MouseCapture.wants_capture(true, false, true, true), "touch")


func test_node_runs_while_paused_and_releases_on_exit() -> void:
	var node := MouseCapture.new()
	check_eq(node.process_mode, Node.PROCESS_MODE_ALWAYS, "runs while paused")
	tree.root.add_child(node)
	node.free()
	check_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE, "visible after leaving the tree")
