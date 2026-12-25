extends TestCase
## The player's torches over time (09 §3.1): the held torch goes out after
## being wet long enough (swimming or rain on the player), a lit torch that
## burned to its end is used up in the bag or in the hands.

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _torch: ItemDef
var _now := 0.0
var _cfg := {
	"item": "brand",
	"burn_gmin": 50.0,
	"out_gmin": 3.0,
	"rain_above": 0.4,
	"level": 2,
	"ground_reach_m": 0.5
}


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_messages.clear()
	_now = 0.0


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
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.clock_now = func() -> float: return _now
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	check(_player.torch_rules.setup(_cfg), ", ".join(_player.torch_rules.errors))
	_torch = ItemDef.new()
	_torch.id = &"brand"
	_torch.hold = &"1h"
	_torch.stack = 5
	return true


## A lit torch in belt slot `slot`, lit at minute 0.
func _lit_torch(slot: int) -> ItemStack:
	var s := ItemStack.of(_torch)
	_player.torch_rules.light(s, 0.0)
	_player.inventory.slots[slot] = s
	return s


## Moves the clock to `gmin` over a few frames.
func _to(gmin: float) -> void:
	var from := _now
	for i in 4:
		_now = from + (gmin - from) * (i + 1) / 4.0
		await tree.physics_frame


func test_the_off_hand_torch_goes_out_while_swimming() -> void:
	if not _ready_player():
		return
	var lit := _lit_torch(0)
	_player.offhand.toggle(null, -1, 0.0)
	check_eq(_player.offhand.held(), lit, "in the off hand")
	await _to(10.0)
	check(TorchRules.is_lit(lit, 10.0), "dry: still lit")
	_player.motor.state = PlayerMotor.State.SWIMMING
	await _to(12.0)
	check(TorchRules.is_lit(lit, 12.0), "2 minutes in the water: lit")
	await _to(14.0)
	check(not TorchRules.is_lit(lit, 14.0), "3 minutes: out")
	check(_messages.has("msg.torch_out"), "told")


func test_a_lit_torch_in_the_right_hand_goes_out_in_heavy_rain() -> void:
	if not _ready_player():
		return
	var lit := _lit_torch(1)
	_player.select_belt(1)
	_player.vitals.rain_on = 0.9
	await _to(1.0)
	await _to(5.0)
	check(not TorchRules.is_lit(lit, 5.0), "out in the rain")


func test_a_burnt_out_torch_is_used_up() -> void:
	if not _ready_player():
		return
	_lit_torch(3)  # in the bag
	var in_hands := ItemStack.of(_torch)
	_player.torch_rules.light(in_hands, 0.0)
	_player.hold_stack(in_hands, -1)
	await _to(49.0)
	check(_player.inventory.slots[3] != null and _player.held_stack == in_hands, "burning at 49")
	await _to(51.0)
	check(_player.inventory.slots[3] == null, "used up in the bag")
	check(_player.held_stack == null, "and in the hands")
	check(_messages.has("msg.torch_out"), "told")


func _light_on(look: Node3D) -> FireLight:
	var burns := look.get_node_or_null(^"TorchFlame") as TorchFlame if look != null else null
	return burns.light if burns != null else null


func test_a_held_lit_torch_gives_light() -> void:
	if not _ready_player():
		return
	var unlit := ItemStack.of(_torch)
	_player.inventory.slots[0] = unlit
	_player.select_belt(0)
	await _to(1.0)
	check(_light_on(_player.hands.held) == null, "an unlit torch: no light")
	_player.torch_rules.light(unlit, 1.0)
	await _to(2.0)
	var light := _light_on(_player.hands.held)
	check(light != null and light.visible, "lit: a light on it")
	if light != null:
		check_eq(light.level, 2, "at the torch level")
	unlit.lit_until = -1.0  # put out
	await _to(3.0)
	check(_light_on(_player.hands.held) == null, "out: no light")
	_player.release_held()
	var off := _lit_torch(1)
	off.lit_until = 100.0
	_player.offhand.toggle(null, -1, 3.0)
	await _to(4.0)
	check(_light_on(_player.hands.held_left) != null, "in the off hand too")
