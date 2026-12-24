extends TestCase
## The camp (16 §2, free pieces): what stands where, saved and set up again,
## what packing up gives back, and plants kept out from under it.

var _game: Game
var _camp: Camp


func before_each() -> void:
	_game = Game.new()  # not in the tree: only its world and clock are used
	_game.world = WorldData.new()
	check(_game.world.load_dir(ContentDB.SAMPLE_ROOT + "/world"))
	_camp = Camp.new()
	_camp._game = _game
	tree.root.add_child(_camp)


func after_each() -> void:
	_camp.free()
	_game.free()


## A piece standing in for one of the content, which these tests do without.
static func _piece() -> PieceDef:
	return ContentDB.piece(StringName(ContentDB.ids("pieces")[0]))


func test_a_piece_is_chosen_like_a_recipe() -> void:
	var p := _piece()
	var r := RecipeDef.for_piece(p)
	check_eq(r.piece, p.id)
	check_eq(r.station, &"hand")
	check_eq(r.inputs, p.cost)
	var options := 0
	for slot: Array in p.cost:
		options += slot.size()
	check_eq(r.unlock.size(), options, "met by any of what it costs")


func test_circles_cover_a_long_piece() -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.7), Vector3(5.0, 1.0, -3.0))
	for size: Vector3 in [Vector3(0.7, 0.1, 1.9), Vector3(1.0, 0.6, 0.5), Vector3.ONE]:
		var holes := Camp.holes_of(size, at)
		for x: float in [-0.5, -0.2, 0.0, 0.3, 0.5]:
			for z: float in [-0.5, -0.1, 0.25, 0.5]:
				var p := at * Vector3(size.x * x, 0.0, size.z * z)
				var inside := false
				for h in holes:
					inside = inside or Vector2(p.x - h.x, p.z - h.y).length() <= h.z + 0.001
				check(inside, "%s at %.2f, %.2f" % [size, x, z])


func test_a_tent_has_two_slopes_and_a_back() -> void:
	var size := Vector3(1.8, 1.4, 2.4)
	var shapes := Camp.canvas_shapes(size)
	check_eq(shapes.size(), 3)
	for i in 2:
		var half := (shapes[i].shape as BoxShape3D).size.x * 0.5
		var ends := [
			shapes[i].transform * Vector3(-half, 0.0, 0.0),
			shapes[i].transform * Vector3(half, 0.0, 0.0)
		]
		var ridge := ends.filter(
			func(p: Vector3) -> bool: return p.distance_to(Vector3(0, 1.4, 0)) < 0.01
		)
		check_eq(ridge.size(), 1, "one end at the ridge")
	for s in shapes:
		s.free()


func test_what_is_not_a_camp_is_refused() -> void:
	check(not _camp.load_save({"a": 1}), "no list")
	check(_camp.load_save(null), "nothing saved")
	check(_camp.load_save([{"id": "tent"}, 5, {"at": [1], "turn": []}]), "broken ones are skipped")
	check_eq(_camp.pieces.size(), 0)
	check(not _camp.pack(77), "no such piece")


func test_a_box_is_taken_apart_only_when_empty() -> void:
	var b := CampBox.new()
	b.sid = 4
	b.capacity = 3
	tree.root.add_child(b)
	b.item_container().opened = true
	check(b.is_empty())
	b.item_container().items.slots[1] = ItemStack.of(
		ContentDB.item(StringName(ContentDB.ids("items")[0])), 1
	)
	check(not b.is_empty())
	b.free()


func test_of_a_fires_wood_only_whole_pieces_come_back() -> void:
	var wood: ItemDef = null
	var other: ItemDef = null
	for id: String in ContentDB.ids("items"):
		var d := ContentDB.item(StringName(id))
		if d.fuel_class != &"" and d.fuel_gmin > 0.0:
			wood = d
		elif d.fuel_class == &"":
			other = d
	check(wood != null and other != null, "the sample has both")
	if wood == null or other == null:
		return
	var paid := [{"item": String(other.id), "qty": 5}, {"item": String(wood.id), "qty": 3}]
	check_eq(Camp.returned(paid, null).size(), 2, "of other pieces everything")
	var place := FirePlace.new()
	place.fire.kindling = [[wood.id, wood.fuel_gmin], [wood.id, wood.fuel_gmin * 0.4]]
	var back := Camp.returned(paid, place)
	check_eq(back, [paid[0], {"item": wood.id, "qty": 1}])
	place.free()


func test_of_what_was_mixed_only_rubble_is_left() -> void:
	var paid := [{"item": "beam", "qty": 5}, {"item": "mud", "qty": 6}]
	var rubble := {"item": "grit", "share": 0.5}
	check_eq(
		Camp.left_of(paid, 1.0, &"mud", rubble),
		[{"item": &"beam", "qty": 5}, {"item": &"grit", "qty": 3}],
		"taken down"
	)
	check_eq(
		Camp.left_of(paid, 0.5, &"mud", rubble),
		[{"item": &"beam", "qty": 2}, {"item": &"grit", "qty": 3}],
		"fallen down"
	)
	check_eq(Camp.left_of([{"item": "mud", "qty": 1}], 1.0, &"mud", rubble), [], "too little")
