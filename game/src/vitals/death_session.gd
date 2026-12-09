class_name DeathSession
extends RefCounted
## Times a death (13 §7): the collapse, then the fade to white (fading
## signal), then the return (returned signal), after which the owner moves
## and restores the player. Real seconds.

signal fading(seconds: float)
signal returned

enum Phase { NONE, COLLAPSE, FADE }

var rules := DeathRules.new()
var phase := Phase.NONE

var _left_s := 0.0


## Uses the "death" tuning group; false with rules.errors.
func setup(cfg: Dictionary) -> bool:
	return rules.setup(cfg)


## Starts a death; false when one is already running.
func begin() -> bool:
	if phase != Phase.NONE:
		return false
	phase = Phase.COLLAPSE
	_left_s = rules.collapse_s()
	return true


func active() -> bool:
	return phase != Phase.NONE


## Moves the death on by `delta` real seconds.
func tick(delta: float) -> void:
	if phase == Phase.NONE:
		return
	_left_s -= delta
	if _left_s > 0.0:
		return
	if phase == Phase.COLLAPSE:
		phase = Phase.FADE
		_left_s = rules.fade_s()
		fading.emit(_left_s)
	else:
		phase = Phase.NONE
		returned.emit()
