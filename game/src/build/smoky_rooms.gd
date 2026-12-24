class_name SmokyRooms
extends Node
## Smoke of open fires indoors (09 §3.5): a storey of a building in which one
## burns fills up within smoke_fill_s while everything is shut; an open door
## or window lets it out within smoke_clear_s. Who stands in a full one takes
## the effect "smoke". Numbers: the "fire" tuning group.

const EFFECT := "smoke"
const LOOK_S := 0.5
const KEYS: Array[String] = ["smoke_fill_s", "smoke_clear_s", "warmth_enclosure"]
## Embers do not smoke enough to fill a room.
const SMOKES_FROM := 2

## [structure, storey] -> how full of smoke it is, 0..1.
var rooms := {}
## How thick the smoke is around the player, 0..1.
var thickness := 0.0

var _cfg := {}
var _buildings: BuildSystem
## Callable(pos) -> [kind, enclosure 0..1].
var _shelter := Callable()
var _since := 0.0


## Off when the "fire" tuning `cfg` has no numbers for it.
func setup(cfg: Dictionary, buildings: BuildSystem, shelter: Callable) -> void:
	_cfg = cfg if cfg.has_all(KEYS) else {}
	_buildings = buildings
	_shelter = shelter


## Moves the smoke on by `delta` real seconds for a player at `pos`; true
## when it is time to feel it again.
func advance(delta: float, pos: Vector3) -> bool:
	_since += delta
	if _cfg.is_empty() or _since < LOOK_S:
		return false
	var dt := _since
	_since = 0.0
	var fed := _fed()
	for room: Array in fed:
		rooms[room] = minf(1.0, float(rooms.get(room, 0.0)) + dt / float(_cfg.smoke_fill_s))
	for room: Array in rooms.keys():
		if fed.has(room):
			continue
		rooms[room] = float(rooms[room]) - dt / float(_cfg.smoke_clear_s)
		if rooms[room] < 0.001:
			rooms.erase(room)
	thickness = float(rooms.get(_buildings.room_at(pos), 0.0)) if not rooms.is_empty() else 0.0
	return true


## The shut rooms an open fire burns in, as a set.
func _fed() -> Dictionary:
	var out := {}
	for p: FirePlace in get_tree().get_nodes_in_group(FirePlace.GROUP):
		if p.vented or p.fire.enclosed or p.fire.heat_level() < SMOKES_FROM:
			continue
		var room := _buildings.room_at(p.global_position)
		if room.is_empty() or out.has(room) or not _buildings.is_shut(room[0], room[1]):
			continue
		var around: Array = _shelter.call(p.global_position)
		if String(around[0]) != "" and float(around[1]) >= float(_cfg.warmth_enclosure):
			out[room] = true
	return out
