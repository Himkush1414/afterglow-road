class_name SleepSession
extends RefCounted
## One player's sleep (13 §6): starts at a place for some game minutes
## unless the rules refuse; while asleep the clock runs at the sleep time
## multiplier, the vitals sleep with the place's quality and the player
## stands still; ends at the target time or early for the rules' wake
## reason, then signals woke(reason) ("" when slept to the end).

signal woke(reason: String)
## A sleep started.
signal started

## Text keys of the sleep refusal and wake reasons (13 §6, Q-173).
const REFUSAL_LINES := {
	"tired": "sleep.no.awake",
	"cold": "sleep.no.cold",
	"water": "sleep.no.water",
	"damage": "sleep.no.hurt",
}
const WAKE_LINES := {
	"warmth": "wake.cold",
	"hunger": "wake.hunger",
	"thirst": "wake.thirst",
	"health": "wake.hurt",
	"damage": "wake.hurt",
}
var rules := SleepRules.new()
var active := false
## Game minute the sleep ends.
var end_gmin := 0.0

var _player: Player
var _clock: GameClock
var _health_before := 0.0
var _hurts := 0


## Uses the "sleep" tuning group; false with rules.errors.
func setup(cfg: Dictionary) -> bool:
	return rules.setup(cfg)


## Sleeps `p` at a place of `kind` and `enclosure` for `gmin` game minutes
## on `clock`. Returns the refusal reason, or "" when asleep.
func begin(p: Player, clock: GameClock, kind: String, enclosure: float, gmin: float) -> String:
	var refusal := refusal_for(p, clock)
	if refusal != "":
		return refusal
	var v := p.vitals
	_player = p
	_clock = clock
	active = true
	end_gmin = clock.now_gmin + gmin
	v.asleep = true
	v.sleep_quality = rules.quality(kind, enclosure)
	_health_before = v.health
	_hurts = v.hurts
	p.reads_input = false
	p.motor.move = Vector2.ZERO
	p.motor.sprint = false
	p.motor.jump_held = false
	clock.time_scale = rules.time_mult()
	started.emit()
	return ""


## Why `p` may not sleep now on `clock`, or "" (already asleep: "asleep").
func refusal_for(p: Player, clock: GameClock) -> String:
	if active:
		return "asleep"
	var in_water := p.motor.is_swimming() or p.motor.is_wading()
	var v := p.vitals
	return rules.refusal(v.rest, clock.clock_hours(), v.warmth, in_water, p.since_damage_s)


## Checks the sleeper once (each physics tick): wakes at the end or early.
func tick() -> void:
	if not active:
		return
	var v := _player.vitals
	var reason := rules.wake_reason(v, _health_before, v.hurts != _hurts)
	_health_before = v.health
	if reason != "" or _clock.now_gmin >= end_gmin:
		wake(reason)


## Ends the sleep now with `reason` and restores the clock and the player.
func wake(reason := "") -> void:
	if not active:
		return
	active = false
	_player.vitals.asleep = false
	_player.reads_input = true
	_clock.time_scale = 1.0
	woke.emit(reason)
