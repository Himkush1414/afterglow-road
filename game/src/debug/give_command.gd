class_name GiveCommand
extends RefCounted
## Developer console command give <item> [n] (n 1..MAX, default 1): puts the
## items into the player's inventory, what does not fit into empty hands,
## and the rest on the ground at the player's feet.

const USAGE := "give <item> [n]"
const MAX := 999
## Height above the player's feet where left-over items are dropped (m).
const DROP_LIFT_M := 0.3


## Adds the command to `console`; it acts on the player of `game` at the
## time it runs.
static func register(console: DebugConsole, game: Game) -> void:
	console.register(
		"give", func(a: PackedStringArray) -> String: return run(game.player, a), USAGE
	)


## Runs the command for `player` with the words after "give"; the reply.
static func run(player: Player, args: PackedStringArray) -> String:
	if player == null:
		return "no player"
	var n := _count(args)
	if n < 1:
		return "usage: " + USAGE
	var def := ContentDB.item(StringName(args[0]))
	if def == null:
		return "unknown item '%s'" % args[0]
	var s := ItemStack.of(def, n, float(player.clock_now.call()))
	var r := player.inventory.take(s, player.hands.held == null)
	if r == Inventory.Take.IN_HANDS and player.hold_stack(s, -1):
		s = null
	if r == Inventory.Take.STORED or s == null:
		return "gave %d %s" % [n, args[0]]
	var left := s.n
	var w := WorldItem.new()
	w.setup(s)
	w.by_player = true
	w.dropped_gmin = float(player.clock_now.call())
	var feet := player.motor.global_position + Vector3.UP * DROP_LIFT_M
	player.place_item.call(w, Transform3D(Basis(), feet))
	return "gave %d %s (%d on the ground)" % [n, args[0], left]


## The count asked for by `args` ([item] or [item, n]); 0 when malformed.
static func _count(args: PackedStringArray) -> int:
	if args.size() == 1:
		return 1
	if args.size() != 2 or not args[1].is_valid_int():
		return 0
	var n := int(args[1])
	return n if n >= 1 and n <= MAX else 0
