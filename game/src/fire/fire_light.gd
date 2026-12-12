class_name FireLight
extends OmniLight3D
## The light of one fire (09 §8, §3.5): colour light_colour; range and energy
## from the heat level (light_range_m[level], light_energy[level]; energy 0:
## off). Flicker: energy × (1 + flicker_fast · n(10 Hz) + flicker_slow ·
## n(1 Hz)) with two noise streams in −1..1. Height above the fire:
## light_lift × the level's flame height (flame_m), at least
## light_lift_min_m (a light on the ground barely lights the ground). Shadows
## are switched by the owner (on the phone path only the nearest fire casts
## them). Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = [
	"light_colour",
	"light_range_m",
	"light_energy",
	"flicker_fast",
	"flicker_fast_hz",
	"flicker_slow",
	"flicker_slow_hz",
	"flame_m",
	"light_lift",
	"light_lift_min_m",
]
## FastNoiseLite's default frequency: one feature per 100 samples.
const NOISE_SCALE := 100.0

## Heat level shown; -1 before the first show_level().
var level := -1
## Energy of the level before the flicker.
var base_energy := 0.0

var _cfg := {}
var _fast := FastNoiseLite.new()
var _slow := FastNoiseLite.new()
var _t := 0.0


## Uses the "fire_fx" tuning group; `seed` varies the flicker between fires.
## False when keys are missing.
func setup(cfg: Dictionary, seed := 0) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	light_color = Color.from_string(str(cfg.light_colour), Color.WHITE)
	_fast.seed = seed * 2
	_slow.seed = seed * 2 + 1
	show_level(0)
	return true


## Shows heat level `lv` (clamped to the tables).
func show_level(lv: int) -> void:
	level = lv
	var ranges: Array = _cfg.light_range_m
	var energies: Array = _cfg.light_energy
	omni_range = float(ranges[clampi(lv, 0, ranges.size() - 1)])
	base_energy = float(energies[clampi(lv, 0, energies.size() - 1)])
	visible = base_energy > 0.0 and omni_range > 0.0
	var flames: Array = _cfg.flame_m
	position.y = maxf(
		float(_cfg.light_lift_min_m),
		float(_cfg.light_lift) * float(flames[clampi(lv, 0, flames.size() - 1)])
	)
	light_energy = flicker(_t)


## Energy at time `t` (seconds) for the current level.
func flicker(t: float) -> float:
	var fast := _fast.get_noise_1d(t * float(_cfg.flicker_fast_hz) * NOISE_SCALE)
	var slow := _slow.get_noise_1d(t * float(_cfg.flicker_slow_hz) * NOISE_SCALE)
	return (
		base_energy
		* (
			1.0
			+ float(_cfg.flicker_fast) * clampf(fast, -1.0, 1.0)
			+ float(_cfg.flicker_slow) * clampf(slow, -1.0, 1.0)
		)
	)


func _process(delta: float) -> void:
	if not visible or _cfg.is_empty():
		return
	_t += delta
	light_energy = flicker(_t)
