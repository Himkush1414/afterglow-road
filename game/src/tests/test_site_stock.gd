extends TestCase
## Paying for what one builds (16 §5, T-16-7): the bag, then the hands, boxes
## and loose things within 10 m, the nearest first.

const RULES := preload("res://src/tests/test_crafting.gd")

var _root: Node3D
var _p: Player
var _inv: Inventory
var _site: SiteStock
var _block: ItemDef


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_p = Player.new()
	_p.reads_input = false
	_p.motor = PlayerMotor.new()
	_p.add_child(_p.motor)
	_root.add_child(_p)
	_inv = Inventory.new()
	check(_inv.setup(ContentDB.tuning("inventory")), ", ".join(_inv.errors))
	_block = RULES._def("block", 10)
	_site = SiteStock.new(_p)
	_site.at = Vector3(100, 0, 100)


func after_each() -> void:
	_root.free()


func _box_at(x: float, n: int) -> ContainerObject:
	var b := ContainerObject.new()
	b.capacity = 4
	_root.add_child(b)
	b.position = _site.at + Vector3(x, 0, 0)
	b.add_to_group(SiteStock.BOXES)
	b.item_container().items.take(ItemStack.of(_block, n), true)
	return b


func _pile_at(x: float, n: int) -> WorldItem:
	var w := WorldItem.new()
	w.setup(ItemStack.of(_block, n))
	w.freeze = true
	_root.add_child(w)
	w.position = _site.at + Vector3(x, 0, 0)
	return w


func test_t_16_7_the_order_of_paying() -> void:
	var box := _box_at(8.0, 5)
	var far_box := _box_at(-11.0, 5)
	var near := _pile_at(3.0, 4)
	var pile := _pile_at(9.0, 4)
	_pile_at(11.0, 4)
	_inv.take(ItemStack.of(_block, 3), true)
	var c := Crafting.new()
	var wall := RULES._recipe("wall", ["", 1], [[{"item": "block", "qty": 14}]], ["start"])
	c.setup([wall], _inv)
	c.site = _site
	check(not c.can_make(wall), "what lies near pays only for pieces")
	wall.piece = &"wall"
	check_eq(c.count_for(wall, &"block"), 16, "3 in the bag, 5 in a box, 8 on the ground")
	check(c.can_make(wall))
	c.make(wall, func(_id: StringName) -> ItemDef: return null)
	check_eq(_inv.count_of(&"block"), 0, "the bag first")
	check_eq(box.item_container().items.count_of(&"block"), 0, "then the box")
	check(near.is_queued_for_deletion(), "then the nearest pile")
	check_eq(pile.stack.n, 2, "and part of the next")
	check_eq(far_box.item_container().items.count_of(&"block"), 5, "not what is 11 m away")
	check(not c.can_make(wall))


func test_what_is_carried_pays_and_teaches() -> void:
	var c := Crafting.new()
	var recipe := RULES._recipe("chop", ["", 1], [[{"item": "block", "qty": 1}]], ["item:block"])
	recipe.piece = &"chop"
	c.setup([recipe], _inv)
	c.site = _site
	check(not c.can_make(recipe), "not known")
	_p.held_stack = ItemStack.of(_block, 1)
	_p.held_slot = -1
	c.look_through()
	check(c.can_make(recipe), "known by carrying one")
	c.make(recipe, func(_id: StringName) -> ItemDef: return null)
	check(_p.held_stack == null, "the hands are empty")
