extends TestCase
## Old hearths: the glow of a landmark, which one the light runs to, the marks
## and the saving, with made-up hearths.


func _slab() -> Node3D:
	var land := Node3D.new()
	for i in 2:
		var show := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		var own := StandardMaterial3D.new()
		own.resource_name = "sign" if i == 0 else "rock"
		mesh.material = own
		show.mesh = mesh
		land.add_child(show)
	return land


func test_only_the_named_surface_gets_a_glow_of_its_own() -> void:
	var a := _slab()
	var look := {"slot": "sign", "colour": "#ff0000", "energy": 4.0}
	var got := OldHearths.glowing(a, look)
	check_eq(got.size(), 1, "one copy for the landmark")
	var sign_mesh := a.get_child(0) as MeshInstance3D
	var rock := a.get_child(1) as MeshInstance3D
	check(sign_mesh.get_surface_override_material(0) == got[0], "the sign shines")
	check(rock.get_surface_override_material(0) == null, "the rock does not")
	check(sign_mesh.mesh.surface_get_material(0) != got[0], "others of its kind stay dark")
	a.free()


func test_the_glow_follows_the_fire() -> void:
	check_eq(OldHearths.glow_for(false, 3), 0.0, "cold")
	check_near(OldHearths.glow_for(true, 0), OldHearths.LEAST_GLOW, 1e-6, "a small fire")
	check_eq(OldHearths.glow_for(true, 4), 1.0, "never more than all of it")


func test_the_light_runs_to_the_next_that_sleeps() -> void:
	var all := OldHearths.new()
	for i in 3:
		var item := {"id": "h%d" % i, "next": "h%d" % (i + 1)}
		all.hearths.append({"item": item, "woken": false})
	var ids := func(i: int) -> String:
		var to := all.next_of(all.hearths[i])
		return to.item.id if not to.is_empty() else ""
	all.hearths[0].woken = true
	check_eq(ids.call(0), "h1")
	all.hearths[1].woken = true
	check_eq(ids.call(0), "h2", "one that is awake is left out")
	all.hearths[2].woken = true
	check_eq(ids.call(2), "", "all awake")
	all.hearths[1].woken = false
	check_eq(ids.call(2), "h1", "back to one that was passed")
	all.free()


func test_in_the_game_one_wakes_and_is_saved() -> void:
	await App.start_game("slot_1", true)
	var all := Game.current.get_node_or_null(^"OldHearths") as OldHearths
	if all == null or all.hearths.is_empty() or Game.current.player == null:
		check(true, "skipped: no hearths or no body scenes")
		return
	all.set_process(false)
	var one := all.hearths[0]
	var fire := (one.place as FirePlace).fire
	check(all.marks().is_empty(), "nothing on the map at first")
	for id: String in ["dry_grass", "stick", "stick", "stick", "firewood"]:
		fire.add(ContentDB.item(StringName(id)))
	check(fire.ignite(Game.current.clock.now_gmin), "it takes fire")
	all._process(1.0)
	check(one.woken and one.glow > 0.0, "it wakes")
	check_eq(all.marks().size(), mini(2, all.hearths.size()), "itself and where the light ran")
	var saved: Variant = all.to_save()
	all.load_save({})
	check(not one.woken, "another game")
	all.load_save(saved)
	check(one.woken and fire.is_lit(), "this one still burns")
