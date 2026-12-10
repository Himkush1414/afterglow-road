class_name WorldRules
extends RefCounted
## A world's rules (11 §7, Q-185): a preset id from the tuning's presets, or
## CUSTOM with a map of chosen values. Each rule is a number (drain, cold,
## damage, yield, wear, gmin_real_s) or the on-death choice. Custom numbers
## are clamped to their ranges, a custom on-death outside the choices and
## any missing custom value take the default preset's. Saved in the save's
## meta as `difficulty` and `custom` (11 §9). Numbers: the "world_rules"
## tuning group.

const CUSTOM := "custom"
const ON_DEATH := "on_death"
const KEYS: Array[String] = ["presets", "ranges", "default", "on_death_choices"]

var errors: PackedStringArray = []
## A preset id or CUSTOM.
var difficulty := ""
## Chosen values while CUSTOM (already clamped).
var custom := {}

var _cfg := {}


## Uses the "world_rules" tuning group and starts at its default preset;
## false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("world_rules: missing %s" % key)
	if errors.is_empty() and not (cfg.presets as Dictionary).has(cfg.default):
		errors.append("world_rules: default %s is not a preset" % cfg.default)
	if not errors.is_empty():
		return false
	_cfg = cfg
	difficulty = str(cfg.default)
	custom = {}
	return true


func is_configured() -> bool:
	return not _cfg.is_empty()


## The preset ids, in the tuning's order.
func presets() -> Array[String]:
	var out: Array[String] = []
	for id: String in _cfg.get("presets", {}):
		out.append(id)
	return out


## Picks preset `id` (custom values are kept for a later switch back);
## false for an unknown id.
func use_preset(id: String) -> bool:
	if not (_cfg.get("presets", {}) as Dictionary).has(id):
		return false
	difficulty = id
	return true


## Switches to CUSTOM with `values` (rule -> value), clamped; unknown rules
## and invalid choices are dropped.
func use_custom(values: Dictionary) -> void:
	difficulty = CUSTOM
	custom = {}
	for key: Variant in values:
		var v: Variant = _clean(str(key), values[key])
		if v != null:
			custom[str(key)] = v


## The value of `rule` under the current rules (null for an unknown rule).
func value(rule: String) -> Variant:
	if difficulty == CUSTOM and custom.has(rule):
		return custom[rule]
	var preset: Dictionary = _cfg.presets.get(
		difficulty if difficulty != CUSTOM else str(_cfg.default), {}
	)
	return preset.get(rule)


## A number rule as a float (1.0 when unknown).
func mult(rule: String) -> float:
	var v: Variant = value(rule)
	return float(v) if v is float or v is int else 1.0


func on_death() -> String:
	return str(value(ON_DEATH))


## {difficulty, custom} for the save's meta.
func to_meta() -> Dictionary:
	return {"difficulty": difficulty, "custom": custom.duplicate()}


## Takes `difficulty` and `custom` from a save's meta; an unknown difficulty
## falls back to the default preset. False when it fell back.
func load_meta(meta: Dictionary) -> bool:
	var d := str(meta.get("difficulty", ""))
	if d == CUSTOM:
		var c: Variant = meta.get("custom", {})
		use_custom(c if c is Dictionary else {})
		return true
	if use_preset(d):
		custom = {}
		return true
	difficulty = str(_cfg.get("default", ""))
	custom = {}
	return false


## `v` made valid for `rule`, or null when it cannot be.
func _clean(rule: String, v: Variant) -> Variant:
	if rule == ON_DEATH:
		return str(v) if (_cfg.on_death_choices as Array).has(str(v)) else null
	var range_v: Variant = (_cfg.ranges as Dictionary).get(rule)
	if not (range_v is Array) or not (v is float or v is int):
		return null
	return clampf(float(v), float(range_v[0]), float(range_v[1]))
