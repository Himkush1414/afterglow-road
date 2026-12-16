class_name GroundFlame
extends Node3D
## A small flame lying on the ground (09 §3.1: a dropped burning torch keeps
## burning, spread radius from its tuning). FireSpread reaches burnables
## within `reach_m` of it, whatever the wind, and moves it on to game
## minute `ends_gmin`, when `out` is emitted once.

## The flame burned to its end.
signal out

## Node group every ground flame joins.
const GROUP := &"ground_flames"

## Spread reach from this node, metres.
var reach_m := 0.0
## Game minute it burns until.
var ends_gmin := 0.0
var burning := true


func _enter_tree() -> void:
	add_to_group(GROUP)


## Moves to game minute `now`: at its end it stops burning (emits `out` once).
func advance_to(now: float) -> void:
	if burning and now >= ends_gmin:
		burning = false
		out.emit()
