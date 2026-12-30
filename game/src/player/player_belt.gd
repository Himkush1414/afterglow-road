class_name PlayerBelt
extends RefCounted
## What the right hand takes from the belt (12 §5): a slot by its number, the
## next or previous one, and putting away. Selecting the held slot again, an
## empty slot, or the stow key empties the hands; the stow key also takes the
## last thing out again. Something held from the world, not from a slot, goes
## into the bag first; with no room there the hands stay as they are ("hands
## full").

var _p: Player
## The stack put away last, to take out again.
var _last: ItemStack


func _init(player: Player) -> void:
	_p = player


## Takes the item of belt slot `n` in hand.
func select(n: int) -> void:
	if n < 0 or n >= _p.inventory.belt_slots:
		return
	var again := n == _p.held_slot
	if not put_away() or again:
		return
	var s: ItemStack = _p.inventory.slots[n]
	if s != null:
		_p.hold_stack(s, n)


## Steps the held belt slot by `dir` (wrapping).
func step(dir: int) -> void:
	var count := _p.inventory.belt_slots
	if count <= 0:
		return
	var from := _p.held_slot if _p.held_slot >= 0 else (-1 if dir > 0 else count)
	select(posmod(from + dir, count))


## The stow key: empties the hands, or takes out again what was put away.
func stow() -> void:
	if _p.held_stack != null:
		put_away()
		return
	var slot := _p.inventory.slots.find(_last) if _last != null else -1
	if slot >= 0:
		_p.hold_stack(_last, slot)


## Empties the hands; false when what they hold fits nowhere.
func put_away() -> bool:
	var s := _p.held_stack
	if s == null:
		return true
	if _p.held_slot >= 0:
		_last = s
		_p.release_held()
		return true
	if s.lit_until >= 0.0 and _p.torch_rules.struck(s.def) != "":
		_p.release_held()  # a burning match is thrown away
		return true
	if _p.inventory.space_for(s) < s.n:
		_p.message.emit("msg.hands_full", {})
		return false
	_p.release_held()
	s.lit_until = -1.0
	_p.inventory.take(s, false)
	return true
