class_name SiteStock
extends RefCounted
## What lies ready near a building site besides the bag (16 §5): what is
## carried in the hands, then the player's boxes, then loose things on the
## ground, each nearest first and within NEAR_M of the site. What is mixed in
## a trough stays there until it is built with: it pays within TROUGH_M.

const NEAR_M := 10.0
const TROUGH_M := 12.0
## The group of the boxes that may pay (with item_container()).
const BOXES := &"camp_boxes"
## The group of the mixing troughs (CampTrough).
const TROUGHS := &"camp_troughs"

## Where is built; not finite: where the player stands.
var at := Vector3.INF

var _player: Player


func _init(player: Player) -> void:
	_player = player


## The kind of thing carried in the hands that is not in the bag, or &"".
func carried() -> StringName:
	return _in_hands().def.id if _in_hands() != null else &""


## How many of `id` there are.
func count_of(id: StringName) -> int:
	var n := 0
	var held := _in_hands()
	if held != null and held.def.id == id:
		n += held.n
	for box in _boxes():
		n += (box.call(&"item_container") as ItemContainer).items.count_of(id)
	for w: WorldItem in _loose(id):
		n += w.stack.n
	for t in _troughs(id):
		n += t.mix.ready(t.clock_now.call())
	return n


## Takes up to `n` of `id`; returns how many were there.
func take_out(id: StringName, n: int) -> int:
	var left := n
	var held := _in_hands()
	if held != null and held.def.id == id and left > 0:
		var part := mini(left, held.n)
		left -= part
		held.n -= part
		if held.n == 0:
			_player.release_held()
	for box in _boxes():
		if left > 0:
			left -= (box.call(&"item_container") as ItemContainer).items.take_out(id, left)
	for w: WorldItem in _loose(id):
		var part := mini(left, w.stack.n)
		left -= part
		if part == w.stack.n:
			w.get_parent().remove_child(w)
			w.queue_free()
		elif part > 0:
			w.stack.n -= part
			w.refresh()
	for t in _troughs(id):
		left -= t.mix.draw(left, t.clock_now.call())
		t.refresh()
	return n - left


func _in_hands() -> ItemStack:
	return _player.held_stack if _player.held_slot < 0 else null


func _boxes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	out.assign(_player.get_tree().get_nodes_in_group(BOXES))
	return _near(out)


func _loose(id: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for w: WorldItem in _player.get_tree().get_nodes_in_group(WorldItem.GROUP):
		if w.stack.def.id == id and w.flame == null and not w.is_queued_for_deletion():
			out.append(w)
	return _near(out)


## The troughs near the site in which `id` is mixed.
func _troughs(id: StringName) -> Array[CampTrough]:
	var all: Array[Node3D] = []
	all.assign(_player.get_tree().get_nodes_in_group(TROUGHS))
	var out: Array[CampTrough] = []
	for t: CampTrough in _near(all, TROUGH_M):
		if t.mix.output() == id and not t.is_queued_for_deletion():
			out.append(t)
	return out


## Those of `nodes` within `most_m` of the site, the nearest first.
func _near(nodes: Array[Node3D], most_m := NEAR_M) -> Array[Node3D]:
	var from := at if at.is_finite() else _player.motor.global_position
	var out := nodes.filter(
		func(n: Node3D) -> bool: return n.global_position.distance_to(from) <= most_m
	)
	out.sort_custom(
		func(a: Node3D, b: Node3D) -> bool:
			return (
				a.global_position.distance_squared_to(from)
				< b.global_position.distance_squared_to(from)
			)
	)
	return out
