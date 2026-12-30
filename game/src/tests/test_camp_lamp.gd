extends TestCase
## A lamp that stands (Camp): lit and put out with a tap, its fuel goes down
## with the clock, and saving keeps it.

var _now := 0.0
var _root: Node3D
var _player: Player


func before_each() -> void:
	_now = 0.0
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	_player.clock_now = func() -> float: return _now
	return check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors))


## The first lamp of the content with fuel, in a stand; null without one.
func _lamp() -> CampLamp:
	var torch: Dictionary = ContentDB.tuning("fire").get("torch", {})
	for id: String in torch.get("lamps", {}):
		var l := CampLamp.new()
		l.stack = ItemStack.of(ContentDB.item(StringName(id)))
		l.clock_now = func() -> float: return _now
		_root.add_child(l)
		return l
	return null


func test_a_tap_lights_it_and_puts_it_out() -> void:
	if not _ready_player():
		return
	var l := _lamp()
	if l == null:
		return
	l.press(_player)
	check(not l.is_lit(), "nothing to light it with")
	var igniter := ContentDB.item(StringName(str(_player.torch_rules.lit_with()[0])))
	_player.inventory.slots[0] = ItemStack.of(igniter)
	l.press(_player)
	check(l.is_lit(), "lit")
	var full := l.stack.def.tool.durability
	_now = 10.0
	var kept := l.to_save()
	l.press(_player)
	check(not l.is_lit(), "out")
	check_eq(l.stack.dur, full - 10, "ten minutes of fuel are gone")
	l.load_save(kept)
	check(l.is_lit(), "burns again after loading")
	_now = full + 1.0
	l._process(0.1)
	check(not l.is_lit(), "burnt down")
	check_eq(l.stack.dur, 0, "no fuel left")
	l.press(_player)
	check(not l.is_lit(), "needs fuel")
	_player.inventory.slots[1] = ItemStack.of(
		ContentDB.item(StringName(_player.torch_rules.fuel_of(l.stack.def)))
	)
	_player.inventory.slots[0] = ItemStack.of(igniter)
	l.press(_player)
	check(l.is_lit(), "filled and lit")
