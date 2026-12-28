class_name ExploreMode
extends RefCounted
## A developer's way to look at the world in peace: started with the argument
## "--explore" (tools/explore.bat), needs, stamina, damage and the weight of
## the bag do not count, their meters are hidden, everything can be made at
## once from nothing, and every game, new or
## continued, begins awake at one place (the "explore" tuning group). DevTools
## adds keys and a location panel. It exists only where
## App.is_dev() is true and is never saved: without the argument the game is
## as always.

const FLAG := "--explore"

## Switches it on without the argument (tests).
static var forced := false


static func on() -> bool:
	return forced or (App.is_dev() and OS.get_cmdline_user_args().has(FLAG))


## Frees `player` from needs, stamina and damage when it is on.
static func apply(player: Player) -> void:
	player.vitals.held = on()
	player.stamina.endless = on()


## Map position where a game begins; `usual` when it is off or the
## content names no place.
static func start(usual: Vector3) -> Vector3:
	var at: Array = ContentDB.tuning("explore").get("start", [])
	return Vector3(float(at[0]), 0.0, float(at[1])) if on() and at.size() == 2 else usual


## The direction a game looks in at first, from map position `from`.
static func yaw(from: Vector3) -> float:
	var to: Array = ContentDB.tuning("explore").get("look_to", [])
	return atan2(from.x - float(to[0]), from.z - float(to[1])) if on() and to.size() == 2 else 0.0
