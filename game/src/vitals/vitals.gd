class_name Vitals
extends RefCounted
## One player's vitals (13 §2, §3, §12, Q-169): health, hunger, thirst,
## warmth and rest (0..max) and wetness (0..1). Hunger and thirst drain per
## game hour, times the sprinting or working multipliers (they multiply;
## asleep replaces both), hunger faster while warmth is below cold_below;
## rest drains while awake and rises asleep by the sleep quality. Every
## need at 0 costs health per game hour; health regenerates while hunger,
## thirst and warmth are above and rest above their regen_above values
## (faster asleep). Time runs in sub-steps
## of at most step_gmin game minutes, each reading the state at its start,
## so long jumps do not skip thresholds. With a Thermal model and climate
## conditions set, each sub-step also changes warmth by the warmth rate at
## the current wetness (cold_mult on losses) and wetness by the rain on the
## player or by drying, and moves the conditions' clock hour on (Q-170).
## With status effects set, each sub-step applies their thirst multiplier,
## damage and healing, prorated by the part of the step they cover.
## Stamina is PlayerStamina's. The world rules scale the drain, the damage
## and the cold. Numbers: the "vitals" tuning group.

const KEYS: Array[String] = [
	"max",
	"hunger_per_gh",
	"thirst_per_gh",
	"rest_per_gh",
	"rest_asleep_per_gh",
	"drain_working_mult",
	"drain_sprinting_mult",
	"drain_asleep_mult",
	"cold_below",
	"cold_hunger_mult",
	"regen_hp_per_gh",
	"regen_asleep_mult",
	"regen_above",
	"zero_hp_per_gh",
	"start",
	"step_gmin",
]
const NEEDS: Array[String] = ["hunger", "thirst", "warmth", "rest"]
const VALUES: Array[String] = ["health", "hunger", "thirst", "warmth", "rest", "wetness"]
const GMIN_PER_GH := 60.0

var errors: PackedStringArray = []
var health := 0.0
var hunger := 0.0
var thirst := 0.0
var warmth := 0.0
var rest := 0.0
var wetness := 0.0
## Set by the owner before advancing (13 §3).
var sprinting := false
var working := false
var asleep := false
## Quality of the current sleep place, 0..1 (13 §6): scales rest gained.
var sleep_quality := 1.0
## Times damage was taken through hurt() (falls, drowning, attacks).
var hurts := 0
## World rules (11 §7): hunger and thirst drain, damage taken, cold.
var drain_mult := 1.0
var damage_mult := 1.0
var cold_mult := 1.0
## Warmth and wetness model and its inputs (13 §4), set by the owner; no
## warmth or wetness change without them.
var thermal: Thermal
var climate: Thermal.Conditions
## Rain on the player (intensity × exposure), the outer garment's wet-gain
## multiplier and the drying multiplier (fires).
var rain_on := 0.0
var wet_gain_mult := 1.0
var dry_mult := 1.0
## Felt temperature at the last step, °C.
var felt_c := 0.0
## Status effects (13 §5), set by the owner, and the clock's real seconds
## per game minute for effects timed in real seconds.
var effects: StatusEffects
var gmin_real_s := 2.0
## Health and needs stay full, nothing hurts (ExploreMode).
var held := false

var _cfg := {}
var _at_gmin := -1.0  # game minute run_to reached; -1: not yet
var _clock_gmin := 0.0  # game minute of the current sub-step (effects)


## Uses the "vitals" tuning group and takes the start values; false with
## `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("vitals: missing %s" % key)
	for group: String in ["regen_above", "zero_hp_per_gh"]:
		for need in NEEDS:
			if cfg.has(group) and not (cfg[group] as Dictionary).has(need):
				errors.append("vitals: missing %s.%s" % [group, need])
	for v in VALUES:
		if cfg.has("start") and not (cfg.start as Dictionary).has(v):
			errors.append("vitals: missing start.%s" % v)
	if not errors.is_empty():
		return false
	_cfg = cfg
	reset()
	return true


## The start values (13 §2).
func reset() -> void:
	for v in VALUES:
		set(v, float(_cfg.start[v]))


func _fill() -> void:
	for v in VALUES:
		set(v, 0.0 if v == "wetness" else float(_cfg.max))


## Runs `gmin` game minutes in sub-steps of at most step_gmin.
func advance(gmin: float) -> void:
	var step := float(_cfg.step_gmin)
	while gmin > 0.0:
		var dt := minf(gmin, step)
		_step(dt / GMIN_PER_GH)
		gmin -= dt


## Runs to game minute `now`. The first call, or a `now` before the last
## one (a load moved the clock back), only takes the time.
func run_to(now: float) -> void:
	if held:
		_fill()
	elif _at_gmin >= 0.0 and now > _at_gmin:
		_clock_gmin = _at_gmin
		advance(now - _at_gmin)
	_at_gmin = now
	_clock_gmin = now


## The saved values (04 §3.2 players[].vitals, without stamina).
func to_save() -> Dictionary:
	var d := {}
	for v in VALUES:
		d[v] = get(v)
	return d


## Takes the values of `d` that are numbers, clamped to their ranges; the
## others keep their current values.
func load_save(d: Dictionary) -> void:
	for v in VALUES:
		var x: Variant = d.get(v)
		if x is float or x is int:
			set(v, clampf(float(x), 0.0, 1.0 if v == "wetness" else float(_cfg.max)))


## Adds `amount` to the need or health `name`, within 0..max (no overfill).
func add(name: String, amount: float) -> void:
	set(name, clampf(float(get(name)) + amount, 0.0, float(_cfg.max)))


## Takes `hp` of damage (falls, drowning), scaled by damage_mult.
func hurt(hp: float) -> void:
	if held:
		return
	health = clampf(health - hp * damage_mult, 0.0, float(_cfg.max))
	hurts += 1


## Health change per game hour in the current state: regeneration minus
## the damage of every need at 0.
func health_rate() -> float:
	var top := float(_cfg.max)
	var regen := health < top
	var damage := 0.0
	for need in NEEDS:
		var v: float = get(need)
		if v <= 0.0:
			damage += float(_cfg.zero_hp_per_gh[need])
		if v <= float(_cfg.regen_above[need]):
			regen = false
	var gain := float(_cfg.regen_hp_per_gh) if regen else 0.0
	if asleep:
		gain *= float(_cfg.regen_asleep_mult)
	return gain - damage * damage_mult


## Hunger and thirst drain multiplier in the current state.
func drain_factor() -> float:
	var m := drain_mult
	if asleep:
		return m * float(_cfg.drain_asleep_mult)
	if sprinting:
		m *= float(_cfg.drain_sprinting_mult)
	if working:
		m *= float(_cfg.drain_working_mult)
	return m


func _step(gh: float) -> void:
	var top := float(_cfg.max)
	var dt := gh * GMIN_PER_GH
	var fx := {"thirst_mult": 1.0, "damage_pgh": 0.0, "heal_pgh": 0.0}
	if effects != null:
		fx = effects.rates(_clock_gmin, dt, gmin_real_s)
	var hp := health_rate() + float(fx.heal_pgh) - float(fx.damage_pgh) * damage_mult
	var drain := drain_factor()
	var cold := float(_cfg.cold_hunger_mult) if warmth < float(_cfg.cold_below) else 1.0
	var thirst_drain := float(_cfg.thirst_per_gh) * drain * float(fx.thirst_mult)
	health = clampf(health + hp * gh, 0.0, top)
	hunger = clampf(hunger - float(_cfg.hunger_per_gh) * drain * cold * gh, 0.0, top)
	thirst = clampf(thirst - thirst_drain * gh, 0.0, top)
	if asleep:
		rest = clampf(rest + float(_cfg.rest_asleep_per_gh) * sleep_quality * gh, 0.0, top)
	else:
		rest = clampf(rest - float(_cfg.rest_per_gh) * gh, 0.0, top)
	if thermal != null and climate != null:
		_thermal_step(gh)
	_clock_gmin += dt


func _thermal_step(gh: float) -> void:
	climate.wetness = wetness
	felt_c = thermal.felt_c(climate)
	var rate := thermal.warmth_rate(felt_c, cold_mult)
	warmth = clampf(warmth + rate * gh, 0.0, float(_cfg.max))
	wetness = thermal.wetness_after(wetness, gh * GMIN_PER_GH, rain_on, wet_gain_mult, dry_mult)
	climate.hours = fposmod(climate.hours + gh, Thermal.HOURS_PER_DAY)
