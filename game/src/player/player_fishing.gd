class_name PlayerFishing
extends RefCounted
## Fishing with the held rod (14 §6): Primary casts to the aimed water; when
## something bites, Primary within a moment and held pulls it in. Letting go
## too early, or answering too late, loses it. Walking off or changing the
## held item ends the cast. Numbers: the "fishing" tuning.

## A fish (animal id) was pulled in, from the water at `at`.
signal caught(fish: StringName, at: Vector3)

enum Step { IDLE, CAST, WAIT, BITE, REEL }

const VIBRATE_MS := 80
## Shares of the cast: drawn back until the first, flicked by the second.
const DRAWN := 0.45
const FLICKED := 0.65

var step := Step.IDLE
## Seconds in this step.
var t := 0.0
## Where the float is or goes.
var spot := Vector3.INF
## Seconds until the bite, from the start of the wait.
var bite_s := 0.0
var rng := RandomNumberGenerator.new()
## Hour of the day (0..24) and rain (0..1); the Game sets them.
var hour_now: Callable = func() -> float: return 12.0
var rain_now: Callable = func() -> float: return 0.0

var _p: Player
var _cfg := {}
var _from := Vector3.ZERO
var _line: FishingLine


func _init(player: Player) -> void:
	_p = player


func setup(cfg: Dictionary) -> void:
	_cfg = cfg if FishingRules.is_complete(cfg) else {}


## Whether the right hand holds a rod.
func holds_rod() -> bool:
	var s := _p.held_stack
	return (
		not _cfg.is_empty()
		and s != null
		and s.def.tool != null
		and String(s.def.tool.tool_class) == str(_cfg["class"])
	)


## Primary pressed; false when no rod is held.
func press() -> bool:
	if not holds_rod():
		return false
	match step:
		Step.IDLE:
			_cast()
		Step.WAIT:
			cancel()  # takes the line in
		Step.BITE:
			_go(Step.REEL)
			_line.hook(FishingRules.fish_at(spot, _p.motor.water, _cfg))
	return true


## Primary let go: a fish that is not in yet is gone.
func release() -> void:
	if step == Step.REEL:
		_lose()


func cancel() -> void:
	step = Step.IDLE
	if is_instance_valid(_line):
		_line.queue_free()
	_line = null


func tick(delta: float) -> void:
	if step == Step.IDLE:
		return
	var walked := _p.motor.global_position.distance_to(_from) > float(_cfg.leave_m)
	if walked or not holds_rod() or _p.motor.is_swimming():
		cancel()
		return
	t += delta
	match step:
		Step.CAST:
			if t >= float(_cfg.cast_s):
				_go(Step.WAIT)
				bite_s = FishingRules.bite_in_s(rng, hour_now.call(), rain_now.call(), _cfg)
		Step.WAIT:
			if t >= bite_s:
				_go(Step.BITE)
				_p.message.emit("msg.fish_bites", {})
				if bool(Settings.get_value("controls", "haptics")):
					Input.vibrate_handheld(VIBRATE_MS)
		Step.BITE:
			if t > float(_cfg.react_s):
				_lose()
		Step.REEL:
			if t >= float(_cfg.reel_s):
				_land()
	if is_instance_valid(_line):
		_line.show_step(step, _share())


## The rod's motion in the view (as ToolSwing.motion).
func motion() -> Vector2:
	var s := _share()
	match step:
		Step.CAST:
			var back := smoothstep(0.0, DRAWN, s)
			var flick := smoothstep(DRAWN, FLICKED, s) * (1.0 - smoothstep(FLICKED, 1.0, s))
			return Vector2(back * (1.0 - smoothstep(FLICKED, 1.0, s)), flick)
		Step.BITE:
			return Vector2(0.0, 0.12 * absf(sin(t * 14.0)))
		Step.REEL:
			return Vector2((0.35 + 0.08 * sin(t * 9.0)) * smoothstep(0.0, 0.2, s), 0.0)
	return Vector2.ZERO


func _share() -> float:
	match step:
		Step.CAST:
			return clampf(t / maxf(float(_cfg.cast_s), 0.05), 0.0, 1.0)
		Step.REEL:
			return clampf(t / maxf(float(_cfg.reel_s), 0.05), 0.0, 1.0)
	return 0.0


func _go(to: Step) -> void:
	step = to
	t = 0.0


func _cast() -> void:
	var cam := _p.cam.global_transform
	spot = FishingRules.spot(cam.origin, -cam.basis.z, _p.motor.water, _cfg)
	if not spot.is_finite():
		_p.message.emit("msg.no_fish_here", {})
		return
	_from = _p.motor.global_position
	_go(Step.CAST)
	_line = FishingLine.new()
	var w: Object = _p.motor.water
	var wave_m := float(w.call(&"wave_m", spot)) if w.has_method(&"wave_m") else 0.0
	_line.setup(_p.hands.held, spot, FLICKED, wave_m)
	_p.get_parent().add_child(_line)


func _lose() -> void:
	_p.message.emit("msg.fish_gone", {})
	cancel()


func _land() -> void:
	var fish := FishingRules.fish_at(spot, _p.motor.water, _cfg)
	var rod := _p.held_stack
	cancel()
	caught.emit(fish, _p.chest_position())
	if _p.tools.use.wear_hit(rod):
		_p.tools.broke(rod)
