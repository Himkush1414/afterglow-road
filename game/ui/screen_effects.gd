class_name ScreenEffects
extends ColorRect
## Vitals screen effects (13 §3, Q-178): vision edges desaturate when thirst
## is below thirst_below (deeper towards 0), a slow blink vignette while rest
## is below rest_below and awake, a pulsing red vignette while health is
## below health_below, a grey haze where the air is full of smoke. Hidden
## when no effect is on, so the screen copy costs nothing then. Numbers: the
## "screen_fx" tuning group.

const KEYS: Array[String] = [
	"thirst_below",
	"rest_below",
	"health_below",
	"desat_max",
	"blink_every_s",
	"blink_s",
	"blink_max",
	"pulse_hz",
	"pulse_min",
	"pulse_max",
]
## Haze gained or lost in a real second.
const HAZE_PER_S := 0.4
const SHADER := preload("res://shaders/screen_effects.gdshader")

## Current amounts 0..1, read by tests.
var desat := 0.0
var dark := 0.0
var red := 0.0
var haze := 0.0
## The haze it moves towards, 0..1.
var haze_to := 0.0

var _cfg := {}
var _t := 0.0
var _mat := ShaderMaterial.new()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat.shader = SHADER
	material = _mat
	visible = false


## Uses the "screen_fx" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	return true


## Edge desaturation at `thirst`: 0 at the threshold up to desat_max at 0.
static func desat_of(thirst: float, cfg: Dictionary) -> float:
	var below := float(cfg.thirst_below)
	if thirst >= below or below <= 0.0:
		return 0.0
	return float(cfg.desat_max) * clampf((below - thirst) / below, 0.0, 1.0)


## Blink darkness at `t_s` real seconds: a blink of blink_s every blink_every_s.
static func blink_of(t_s: float, cfg: Dictionary) -> float:
	var phase := fmod(t_s, float(cfg.blink_every_s))
	var lasts := float(cfg.blink_s)
	if lasts <= 0.0 or phase >= lasts:
		return 0.0
	return float(cfg.blink_max) * sin(PI * phase / lasts)


## Red vignette strength at `t_s`: between pulse_min and pulse_max at pulse_hz.
static func pulse_of(t_s: float, cfg: Dictionary) -> float:
	var k := 0.5 - 0.5 * cos(TAU * float(cfg.pulse_hz) * t_s)
	return lerpf(float(cfg.pulse_min), float(cfg.pulse_max), k)


## Advances `delta` real seconds and shows the effects for `v`.
func show_vitals(v: Vitals, delta: float) -> void:
	if _cfg.is_empty():
		return
	_t += delta
	desat = desat_of(v.thirst, _cfg)
	dark = blink_of(_t, _cfg) if v.rest < float(_cfg.rest_below) and not v.asleep else 0.0
	red = pulse_of(_t, _cfg) if v.health < float(_cfg.health_below) else 0.0
	haze = move_toward(haze, haze_to, HAZE_PER_S * delta)
	visible = desat > 0.0 or dark > 0.0 or red > 0.0 or haze > 0.0
	_mat.set_shader_parameter("desat", desat)
	_mat.set_shader_parameter("dark", dark)
	_mat.set_shader_parameter("red", red)
	_mat.set_shader_parameter("haze", haze)
