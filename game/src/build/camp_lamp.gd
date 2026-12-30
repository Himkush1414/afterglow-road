class_name CampLamp
extends CampStation
## A lamp that stands where it was put. A tap lights it, with an igniter and
## fuel from the bag as a lamp in the hand, or puts it out; what is left of the
## fuel stays in it. Numbers: the "stands" of the "torch" entry of the "fire"
## tuning (piece id -> the lamp item it burns like, and what differs).

## The lamp item that burns in it.
var stack: ItemStack
var clock_now := func() -> float: return 0.0

var _numbers := {}
var _flame: TorchFlame


## The lamp `piece` for `game`, with what was `saved` of it; null without its
## numbers.
static func of(piece: PieceDef, game: Game, saved: Variant) -> CampLamp:
	var torch: Dictionary = ContentDB.tuning("fire").get("torch", {})
	var row: Dictionary = (torch.get("stands", {}) as Dictionary).get(String(piece.id), {})
	var item := ContentDB.item(StringName(str(row.get("item", ""))))
	if item == null or item.tool == null:
		return null
	var l := CampLamp.new()
	l._numbers = TorchRules.numbers_of(torch, String(item.id)).merged(row, true)
	l.clock_now = func() -> float: return game.clock.now_gmin
	l.stack = ItemStack.of(item, 1, game.clock.now_gmin)
	l.stack.dur = 0
	if saved is Dictionary:
		l.load_save(saved)
	l.name_key = piece.name_key
	l.height_m = piece.size_m.y
	l.collision_layer = Camp.SOLID
	l.collision_mask = 0
	l.add_child(Camp.look_of(piece))
	l.add_child(Camp._block(piece.size_m))
	l.used.connect(func() -> void: l.press(game.player))
	return l


func _ready() -> void:
	super()
	_show()


## Lights it or puts it out, by `player`.
func press(player: Player) -> void:
	var now: float = clock_now.call()
	if is_lit():
		player.torch_rules.put_out(stack, now)
	elif player.fire_use.strike_for(stack, middle()):
		player.torch_rules.light(stack, now)
		player.inventory.changed.emit()
	_show()


func is_lit() -> bool:
	return TorchRules.is_lit(stack, clock_now.call())


func _process(_delta: float) -> void:
	if stack.lit_until >= 0.0 and not is_lit():
		stack.lit_until = -1.0
		stack.dur = 0
		_show()


func _show() -> void:
	var lit := is_lit()
	interactable.primary_key = "prompt.put_out" if lit else "prompt.light_lamp"
	if lit and _flame == null:
		_flame = TorchFlame.on(self, _numbers)
	elif not lit and _flame != null:
		_flame.queue_free()
		_flame = null


func to_save() -> Dictionary:
	return {"fuel": stack.dur, "until": stack.lit_until}


func load_save(d: Dictionary) -> void:
	stack.dur = clampi(int(d.get("fuel", 0)), 0, stack.def.tool.durability)
	stack.lit_until = float(d.get("until", -1.0))
	if is_node_ready():
		_show()
