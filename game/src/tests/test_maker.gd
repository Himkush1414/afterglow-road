extends TestCase
## Making from the book (Maker): one press, the time it takes, several in a
## row, and why something cannot be made.

const RULES := preload("res://src/tests/test_crafting.gd")

var _inv: Inventory
var _craft: Crafting
var _maker: Maker
var _defs := {}
var _made: Array[StringName] = []


func before_each() -> void:
	for d: ItemDef in [RULES._def("fiber", 20), RULES._def("rope", 5), RULES._def("log", 5)]:
		_defs[d.id] = d
	_inv = Inventory.new()
	check(_inv.setup(ContentDB.tuning("inventory")), ", ".join(_inv.errors))
	_craft = Crafting.new()
	_made.clear()
	_maker = Maker.new()
	_maker.crafting = _craft
	_maker.item_of = func(id: StringName) -> ItemDef: return _defs.get(id)
	_maker.made.connect(func(r: RecipeDef, _left: Array) -> void: _made.append(r.id))


func _knows(more := {}, inputs: Array = [[{"item": "fiber", "qty": 3}]]) -> RecipeDef:
	var r: RecipeDef = RULES._recipe("r_rope", ["rope", 1], inputs, ["start"], more)
	_craft.setup([r] as Array[RecipeDef], _inv)
	return r


func _give(id: String, n: int) -> void:
	_inv.take(ItemStack.of(_defs[StringName(id)], n), true)


func test_one_press_makes_as_many_as_asked() -> void:
	var r := _knows()
	_give("fiber", 10)
	check(_maker.begin(r, 2), "starts")
	check(not _maker.advance(r.time * 0.5), "not yet")
	check_near(_maker.share(), 0.5, 1e-3, "half done")
	check_eq(_inv.count_of(&"fiber"), 10, "nothing is used up before it is finished")
	check(_maker.advance(r.time * 0.6), "the first")
	check(_maker.making == r, "goes on")
	check(_maker.advance(r.time * 1.1), "the second")
	check(_maker.making == null, "done")
	check_eq(_made.size(), 2)
	check_eq(_inv.count_of(&"rope"), 2)
	check_eq(_inv.count_of(&"fiber"), 4)


func test_it_stops_when_something_runs_out() -> void:
	var r := _knows()
	_give("fiber", 5)
	check(_maker.begin(r, 5), "starts")
	_maker.advance(r.time * 1.1)
	check(_maker.making == null, "not enough for another")
	check_eq(_made.size(), 1)
	check(not _maker.begin(r), "does not start")
	check_eq(_maker.hindrance(r), "book.no.parts")
	check_eq(_maker.missing(r), [{"item": &"fiber", "n": 1}] as Array[Dictionary])


func test_the_reasons_in_their_order() -> void:
	var r := _knows({"tool_class": ["chop"]})
	check_eq(_maker.hindrance(r), "book.no.tool")
	r = _knows()
	_give("fiber", 3)
	check_eq(_maker.hindrance(r), "")
	r.station = &"workbench"
	_maker.near = func(id: StringName) -> bool: return id != &"workbench"
	check_eq(_maker.hindrance(r), "book.no.station")
	_craft.free = true
	check_eq(_maker.hindrance(r), "", "with everything free it can be made anywhere")
	_craft.free = false
	r.time_unit = &"gmin"
	check_eq(_maker.hindrance(r), "book.no.fire_work")
	r.time_unit = &"swings"
	check_eq(_maker.hindrance(r), "book.no.blows")
	_craft.known.clear()
	check_eq(_maker.hindrance(r), "book.no.unknown")


func test_what_is_there_counts_once_over_all_needs() -> void:
	var fiber := [{"item": "fiber", "qty": 3}]
	var r := _knows({}, [fiber, fiber])
	_give("fiber", 4)
	var needs := _maker.needs(r)
	check_eq(needs[0].have, 4)
	check_eq(needs[1].have, 1, "three are for the first")


func test_a_piece_asks_for_its_place() -> void:
	var r := _knows()
	r.piece = &"tent"
	_give("fiber", 3)
	var asked: Array[RecipeDef] = []
	_maker.place_wanted.connect(func(x: RecipeDef) -> void: asked.append(x))
	check(_maker.begin(r), "goes on in the world")
	check(asked == [r] and _maker.making == null, "its place is to be chosen")
