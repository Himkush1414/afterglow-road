class_name HudFade
extends RefCounted
## Minimal HUD (18 §4, Q-180): an element's opacity, faded to 0 over fade_s
## once its shown state has stayed the same for idle_s real seconds while
## the fade is on. A change, or the fade being off, shows it fully at once.
## Numbers: the "hud" tuning group (minimal_idle_s, minimal_fade_s).

## Quiet seconds before the fade; never fades until configured.
var idle_s := INF
var fade_s := 0.0
var alpha := 1.0

var _last: Variant = null
var _quiet := 0.0


## Takes the timing from the "hud" tuning group; without it, never fades.
func configure(cfg: Dictionary) -> void:
	idle_s = float(cfg.get("minimal_idle_s", INF))
	fade_s = float(cfg.get("minimal_fade_s", 0.0))


## Takes the element's shown `state` after `delta` real seconds; returns
## its opacity.
func step(state: Variant, delta: float, on: bool) -> float:
	if not on or state != _last:
		_last = state
		_quiet = 0.0
		alpha = 1.0
		return alpha
	_quiet += delta
	var over := _quiet - idle_s
	if fade_s <= 0.0:
		alpha = 0.0 if over >= 0.0 else 1.0
	else:
		alpha = clampf(1.0 - over / fade_s, 0.0, 1.0)
	return alpha
