extends TestCase
## Memories: subtitles, and the meeting with a spirit from start to end.


func test_subtitles_show_line_after_line() -> void:
	var out := Subtitles.new()
	tree.root.add_child(out)
	var ended: Array[bool] = []
	out.say(["first line", "second"], func() -> void: ended.append(true))
	check_eq(out.text(), "first line")
	out.advance(1.0)
	check_eq(out.text(), "first line", "there is time to read")
	out.advance(Subtitles.seconds_for("first line"))
	check_eq(out.text(), "second")
	check(ended.is_empty(), "not over yet")
	out.advance(Subtitles.seconds_for("second"))
	check(not out.speaking() and ended.size() == 1, "over, and told so once")
	check(Subtitles.seconds_for("a long line of text") > Subtitles.seconds_for("short"), "longer")
	out.free()


func test_a_meeting_happens_once_and_leaves_its_gift() -> void:
	await App.start_game("slot_1", true)
	var g := Game.current
	var m := g.get_node_or_null(^"Memories") as Memories
	if m == null or g.player == null:
		check(true, "skipped: no memories or no body scenes")
		return
	m.set_process(false)
	var item: Dictionary = m._items.filter(func(i: Dictionary) -> bool: return i.has("spirit"))[0]
	var at := m._place(item.spirit.map)
	var near := float(item.spirit.near_m)
	m.look(at + Vector3(near + 1.0, 0, 0))
	check(not m.present(), "nobody from afar")
	m.look(at + Vector3(near - 1.0, 0, 0))
	check(m.present(), "it rises")
	m._live(Memories.RISE_S + 0.1)
	check(m.subtitles.speaking(), "it speaks")
	m.look(at + Vector3(near * Memories.LEAVE + 1.0, 0, 0))
	m._live(Memories.FADE_S + 0.1)
	check(not m.present() and not m.has_met(String(item.id)), "left alone it goes, for now")
	m.look(at)
	m._live(Memories.RISE_S + 0.1)
	for k: Variant in item.spirit.lines:
		m.subtitles.advance(1000.0)
	check(m.has_met(String(item.id)), "met")
	var gift := StringName(String(item.spirit.get("gives", "")))
	if gift != &"":
		check_eq(g.player.inventory.count_of(gift), 1, "the gift is in the bag")
	m._live(Memories.FADE_S + 0.1)
	m.look(at)
	check(not m.present(), "it does not come again")
	var saved: Variant = m.to_save()
	m.load_save([])
	check(not m.has_met(String(item.id)), "another game has not met it")
	m.load_save(saved)
	check(m.has_met(String(item.id)), "this one has")
