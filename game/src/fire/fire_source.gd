class_name FireSource
extends Node3D
## A fire (09 §2–§4, §11): a lay of tinder (one piece), kindling (up to
## kindling_max pieces) and fuel (F or H class, up to the type's capacity in
## game minutes), its state, and burning by game minutes: the tinder, then
## the kindling, then the fuel, oldest piece first, at the burn rate. Heat
## level comes from the remaining fuel; at no fuel the fire turns to embers,
## then out with charcoal from the F-class minutes burned. Embers relight
## when tinder or kindling is added. Lighting chances, weather and spread
## arrive with their steps: `try_light()` rolls an attempt, `ignite()` is a
## successful light.

signal changed

enum State { EMPTY, LAID, IGNITING, BURNING, EMBERS, OUT }

const TINDER := &"T"
const KINDLING := &"K"
const FUEL := &"F"
const HOT := &"H"
## add() results that are not ui keys.
const OK := ""
const NOT_FUEL := "not_fuel"
const FIELDS := [
	"types",
	"kindling_max",
	"heat_by_fuel",
	"heat_above",
	"kindling_heat",
	"embers_heat",
	"hot_fuel_heat",
	"embers_gmin",
	"relight_s",
	"charcoal_per_gmin",
	"charcoal_max",
	"rate_wind",
	"rate_rain",
	"rain_out_per_heat",
	"rain_out_gmin",
	"wet_gain_gmin",
	"dry_gmin",
	"douse_liters",
	"smother_max_heat",
	"warmth_c",
	"warmth_radius_m",
	"warmth_enclosure",
	"warmth_enclosed_radius",
	"dries_gmin",
	"burn_core_m",
	"burn_min_heat",
	"burn_hp_s",
	"cook_min_heat",
]
const TYPE_FIELDS := ["capacity_gmin", "classes", "max_heat"]
## Node group every fire joins (03 §4 "Fires").
const GROUP := &"fires"

var kind := ""
var state := State.EMPTY
## [id, gmin left] or empty.
var tinder: Array = []
## [[id, gmin left], …] oldest first.
var kindling: Array = []
## [[id, gmin left, class], …] oldest first.
var fuel: Array = []
var wetness := 0.0
## F-class fuel minutes burned since the fire was last out (charcoal).
var burned_f_gmin := 0.0
var embers_until_gmin := 0.0
## Game minute the fire was last advanced to.
var last_gmin := 0.0
## Charcoal waiting in the ash.
var charcoal := 0
## Real seconds left until embers relight; -1: none pending.
var relight_left_s := -1.0
## Light attempts so far (seeds the rolls).
var attempts := 0
## Game minutes the rain has beaten the heat in a row (09 §3.4).
var rain_gmin := 0.0
## Grill and pot slots (setup_cooking); null without them.
var cooking: FireCooking
## What this fire makes of ore, stone or wood (its type's "work"), or null.
var work: FireWork
## Heat level from which the grill and pots cook (tuning, read at setup).
var cook_min_heat := 0
## Item id of the charcoal this fire leaves (tuning, read at setup).
var charcoal_item := &""
## Fuel classes this type of fire takes.
var classes: Array = []
## Built around with walls: wind and rain do not reach it.
var enclosed := false
## Litres of water that put it out.
var douse_liters := 0.0
var errors: PackedStringArray = []

var _cfg := {}
var _type := {}


## Reads the "fire" tuning for a fire of `fire_kind`; false with `errors`.
## Builds the grill and pot slots of this fire's type ("grill", "pot";
## none when absent) from `recipes` (Array of RecipeDef) and `item_of`; they
## then get the game minutes this fire spends at cook_min_heat or above.
## False with `errors`.
func setup_cooking(recipes: Array, item_of: Callable) -> bool:
	cooking = FireCooking.new()
	var ok := cooking.setup(
		_cfg, int(_type.get("grill", 0)), recipes, item_of, int(_type.get("pot", 0))
	)
	if not ok:
		errors.append_array(cooking.errors)
		cooking = null
	work = null
	if _type.has("work"):
		work = FireWork.new()
		work.setup(_type.work, StringName(kind), recipes, item_of, _cfg.heat_by_fuel)
	return ok


func _init() -> void:
	add_to_group(GROUP)


## What `fires` give at `pos` (a global position) with `enclosure` there:
## [warmth bonuses summed (°C), the fastest drying time (game minutes; 0:
## none dries there), the highest burn rate (HP per real second)]. Distance
## is from each fire's centre.
static func effects_at(fires: Array, pos: Vector3, enclosure := 0.0) -> Array:
	var warmth := 0.0
	var dries := 0.0
	var burn := 0.0
	for f: FireSource in fires:
		var d := f.global_position.distance_to(pos)
		warmth += f.warmth_at(d, enclosure)
		var g := f.dries_gmin_at(d, enclosure)
		if g > 0.0 and (dries == 0.0 or g < dries):
			dries = g
		burn = maxf(burn, f.burn_hp_s_at(d))
	return [warmth, dries, burn]


func setup(cfg: Dictionary, fire_kind: String) -> bool:
	errors.clear()
	for f: String in FIELDS:
		if not cfg.has(f):
			errors.append("fire: missing %s" % f)
	var types: Dictionary = cfg.get("types", {})
	if errors.is_empty() and not types.has(fire_kind):
		errors.append("fire: unknown type %s" % fire_kind)
	if errors.is_empty():
		for f: String in TYPE_FIELDS:
			if not (types[fire_kind] as Dictionary).has(f):
				errors.append("fire: %s missing %s" % [fire_kind, f])
	if not errors.is_empty():
		return false
	_cfg = cfg
	_type = types[fire_kind]
	kind = fire_kind
	cook_min_heat = int(cfg.cook_min_heat)
	charcoal_item = StringName(str(cfg.charcoal_item))
	classes = _type.classes
	enclosed = bool(_type.get("enclosed", false))
	douse_liters = float(cfg.douse_liters)
	return true


## Remaining fuel (F and H) in game minutes.
func fuel_gmin() -> float:
	var total := 0.0
	for p: Array in fuel:
		total += float(p[1])
	return total


func capacity_gmin() -> float:
	return float(_type.get("capacity_gmin", 0.0))


## 0 none, 1 embers or a tinder flame, 2 small (kindling only), then by the
## remaining fuel up to the type's maximum (09 §3.3).
func heat_level() -> int:
	match state:
		State.IGNITING, State.EMBERS:
			return int(_cfg.embers_heat)
		State.BURNING:
			var level := int(_cfg.kindling_heat)
			if not fuel.is_empty():
				level = int(_cfg.heat_above)
				var left := fuel_gmin()
				for step: Array in _cfg.heat_by_fuel:
					if left <= float(step[0]):
						level = int(step[1])
						break
			return mini(level, int(_type.max_heat))
	return 0


## Warmth bonus in °C at `dist_m` from the centre (09 §3.5): the level's
## warmth_c, falling linearly to 0 at its warmth_radius_m; the radius is
## × warmth_enclosed_radius once `enclosure` reaches warmth_enclosure.
func warmth_at(dist_m: float, enclosure := 0.0) -> float:
	var lv := heat_level()
	var radius := _warmth_radius(lv, enclosure)
	if radius <= 0.0:
		return 0.0
	return _per_level(_cfg.warmth_c, lv) * maxf(0.0, 1.0 - maxf(dist_m, 0.0) / radius)


## Game minutes to dry fully from soaked at `dist_m` from the centre (09
## §3.5): the level's dries_gmin inside its warmth radius (scaled as in
## warmth_at); 0 where the fire does not dry.
func dries_gmin_at(dist_m: float, enclosure := 0.0) -> float:
	var lv := heat_level()
	if dist_m >= _warmth_radius(lv, enclosure):
		return 0.0
	return _per_level(_cfg.dries_gmin, lv)


## Health lost per real second at `dist_m` from the centre (09 §3.5): burn_hp_s
## inside burn_core_m once the heat level reaches burn_min_heat, else 0.
func burn_hp_s_at(dist_m: float) -> float:
	if heat_level() < int(_cfg.burn_min_heat) or dist_m >= float(_cfg.burn_core_m):
		return 0.0
	return float(_cfg.burn_hp_s)


func _warmth_radius(lv: int, enclosure: float) -> float:
	var radius := _per_level(_cfg.warmth_radius_m, lv)
	if enclosure >= float(_cfg.warmth_enclosure):
		radius *= float(_cfg.warmth_enclosed_radius)
	return radius


func is_lit() -> bool:
	return state == State.IGNITING or state == State.BURNING or state == State.EMBERS


## Adds one piece of `def` to the lay (09 §3.1); OK, NOT_FUEL or the ui key
## of the refusal (fire.full, fire.needs_heat).
func add(def: ItemDef) -> String:
	var cls := def.fuel_class
	if cls == &"" or def.fuel_gmin <= 0.0 or not classes.has(String(cls)):
		return NOT_FUEL
	match cls:
		TINDER:
			if not tinder.is_empty():
				return "fire.full"
			tinder = [def.id, def.fuel_gmin]
		KINDLING:
			if kindling.size() >= int(_cfg.kindling_max):
				return "fire.full"
			kindling.append([def.id, def.fuel_gmin])
		_:
			if cls == HOT and heat_level() < int(_cfg.hot_fuel_heat):
				return "fire.needs_heat"
			if fuel_gmin() + def.fuel_gmin > capacity_gmin() + 1e-6:
				return "fire.full"
			fuel.append([def.id, def.fuel_gmin, cls])
	if state == State.EMPTY or state == State.OUT:
		state = State.LAID
	elif state == State.EMBERS and (cls == TINDER or cls == KINDLING) and relight_left_s < 0.0:
		relight_left_s = float(_cfg.relight_s)
	changed.emit()
	return OK


## A successful light at game minute `now` (09 §3.2): the tinder starts to
## burn; with `bare` the kindling catches at once where there is no tinder.
## False when the fire is not laid or has nothing that catches.
func ignite(now: float, bare := false) -> bool:
	var thin := bare and not kindling.is_empty()
	if state != State.LAID or (tinder.is_empty() and not thin):
		return false
	state = State.BURNING if tinder.is_empty() else State.IGNITING
	last_gmin = now
	changed.emit()
	return true


## One light attempt (09 §3.2) with `chance_pct`, at game minute `now`, for
## the fire with id `uid`: the roll comes from Rng.for_key(uid × 1000 +
## attempt index). A failure loses the tinder with chance `loss` (0..1).
## Returns fire.caught, fire.failed, fire.needs_tinder, or "" when the fire
## is not laid. The igniter's cost is the caller's.
func try_light(chance_pct: float, loss: float, now: float, uid: int, bare := false) -> String:
	if state != State.LAID:
		return ""
	if tinder.is_empty() and not (bare and not kindling.is_empty()):
		return "fire.needs_tinder"
	var rng := Rng.for_key(uid * 1000 + attempts)
	attempts += 1
	if rng.randf() * 100.0 < chance_pct:
		ignite(now, bare)
		return "fire.caught"
	if rng.randf() < loss:
		tinder = []
		changed.emit()
	return "fire.failed"


## Counts real seconds for the embers relight (09 §3.3); `now`: the game
## minute it takes effect.
func tick_real(delta: float, now: float) -> void:
	if relight_left_s < 0.0:
		return
	if state != State.EMBERS:
		relight_left_s = -1.0
		return
	relight_left_s -= delta
	if relight_left_s > 0.0:
		return
	relight_left_s = -1.0
	advance_to(now)
	if state != State.EMBERS:
		return
	state = State.BURNING if not kindling.is_empty() else State.IGNITING
	changed.emit()


## Burns from the last advance to game minute `now` with the effective wind
## `w_eff` (m/s) and rain load (09 §3.3). A burning fire or embers go out
## wet when the rain load stays above rain_out_per_heat × heat level for
## rain_out_gmin game minutes (09 §3.4); the heat is taken at the start of
## each advance. The lay's wetness follows (`_weather_lay`).
func advance_to(now: float, w_eff := 0.0, rain_load := 0.0) -> void:
	var span := now - last_gmin
	if span <= 0.0:
		return
	var rate := 1.0 + float(_cfg.rate_wind) * w_eff + float(_cfg.rate_rain) * rain_load
	var before := state
	var burning := state == State.BURNING or state == State.EMBERS
	if burning and rain_load > float(_cfg.rain_out_per_heat) * heat_level():
		var need := float(_cfg.rain_out_gmin) - rain_gmin
		if need <= span:
			_burn(last_gmin + maxf(need, 0.0), rate)
			if state == State.BURNING or state == State.EMBERS:
				_go_out()
				wetness = 1.0
			rain_gmin = 0.0
		else:
			rain_gmin += span
	else:
		rain_gmin = 0.0
	_burn(now, rate)
	_weather_lay(span, rain_load)
	if state != before:
		changed.emit()


## Lay wetness over `span` game minutes (09 §3.4): 0 while a flame burns;
## otherwise up by rain_load per wet_gain_gmin, or with no rain load (dry
## weather or cover) down by 1 per dry_gmin; kept within 0..1.
func _weather_lay(span: float, rain_load: float) -> void:
	if state == State.BURNING or state == State.IGNITING:
		wetness = 0.0
	elif rain_load > 0.0:
		wetness = minf(1.0, wetness + rain_load * span / float(_cfg.wet_gain_gmin))
	else:
		wetness = maxf(0.0, wetness - span / float(_cfg.dry_gmin))


## Burns from last_gmin to game minute `now` at `rate` fuel minutes per game
## minute, moving through the states (no events).
func _burn(now: float, rate: float) -> void:
	var left := now - last_gmin
	last_gmin = maxf(last_gmin, now)
	var hot := 0.0
	var worked := 0.0
	while left > 1e-9:
		var at := now - left  # the game minute reached so far
		var was_hot := heat_level() >= cook_min_heat
		var working := work != null and work.is_hot(self)
		var before := left
		match state:
			State.IGNITING:
				left = _burn_tinder(left, rate)
				if tinder.is_empty():
					state = State.BURNING if not kindling.is_empty() else State.LAID
			State.BURNING:
				left = _burn_next(left, rate)
				if tinder.is_empty() and kindling.is_empty() and fuel.is_empty():
					state = State.EMBERS
					embers_until_gmin = now - left
					embers_until_gmin += float(_cfg.embers_gmin)
			State.EMBERS:
				if now < embers_until_gmin:
					left = 0.0
				else:
					left -= embers_until_gmin - at
					_go_out()
			_:
				left = 0.0
		if was_hot:
			hot += before - left
		if working:
			worked += before - left
	if work != null:
		work.run(worked, now)
	if cooking != null:
		cooking.cook(hot, now)


## Douses the fire at game minute `now` with the water container `water`
## (09 §3.4): a lit fire goes out with wetness 1 and the container loses
## douse_liters. False, with nothing changed, when the fire is not lit or
## the container holds less than that.
func douse(water: ItemStack, now: float) -> bool:
	if water == null or not ItemStack.holds_water(water.def) or water.liters < douse_liters:
		return false
	advance_to(now)
	if not is_lit():
		return false
	water.liters -= douse_liters
	_go_out()
	wetness = 1.0
	rain_gmin = 0.0
	changed.emit()
	return true


## Smothers the fire at game minute `now` (09 §3.4): a burning fire of heat
## level ≤ smother_max_heat turns to embers for embers_gmin; unburned pieces
## stay in the lay. False, with nothing changed, otherwise.
func smother(now: float) -> bool:
	advance_to(now)
	if state != State.BURNING or heat_level() > int(_cfg.smother_max_heat):
		return false
	state = State.EMBERS
	embers_until_gmin = maxf(now, last_gmin) + float(_cfg.embers_gmin)
	changed.emit()
	return true


## Takes the charcoal from the ash; the count taken.
func take_charcoal() -> int:
	var n := charcoal
	charcoal = 0
	if n > 0:
		changed.emit()
	return n


func to_save() -> Dictionary:
	var fuel_out: Array = []
	for p: Array in fuel:
		fuel_out.append([String(p[0]), float(p[1])])
	var kindling_out: Array = []
	for p: Array in kindling:
		kindling_out.append([String(p[0]), float(p[1])])
	return {
		"kind": kind,
		"state": State.keys()[state].to_lower(),
		"tinder": String(tinder[0]) if not tinder.is_empty() else "",
		"tinder_left": float(tinder[1]) if not tinder.is_empty() else 0.0,
		"kindling": kindling_out,
		"fuel": fuel_out,
		"wetness": wetness,
		"burned_f_gmin": burned_f_gmin,
		"embers_until_gmin": embers_until_gmin,
		"last_gmin": last_gmin,
		"charcoal": charcoal,
		"attempts": attempts,
		"rain_gmin": rain_gmin,
		"cooking": cooking.to_save() if cooking != null else {},
		"work": work.to_save() if work != null else {},
	}


## Restores `d` from to_save(); `item_of(id) -> ItemDef` gives the fuel
## classes. Unknown items are dropped. The grill and pots load only when
## setup_cooking ran first. False when the state is unknown.
func load_save(d: Dictionary, item_of: Callable) -> bool:
	var i := State.keys().find(str(d.get("state", "")).to_upper())
	if i < 0:
		return false
	state = i as State
	tinder = []
	var t := str(d.get("tinder", ""))
	if t != "" and item_of.call(StringName(t)) != null:
		tinder = [StringName(t), float(d.get("tinder_left", 0.0))]
	kindling = []
	for p: Variant in d.get("kindling", []):
		if p is Array and (p as Array).size() >= 2 and item_of.call(StringName(str(p[0]))) != null:
			kindling.append([StringName(str(p[0])), float(p[1])])
	fuel = []
	for p: Variant in d.get("fuel", []):
		if not (p is Array and (p as Array).size() >= 2):
			continue
		var def: ItemDef = item_of.call(StringName(str(p[0])))
		if def != null:
			fuel.append([def.id, float(p[1]), def.fuel_class])
	wetness = float(d.get("wetness", 0.0))
	burned_f_gmin = float(d.get("burned_f_gmin", 0.0))
	embers_until_gmin = float(d.get("embers_until_gmin", 0.0))
	last_gmin = float(d.get("last_gmin", 0.0))
	charcoal = int(d.get("charcoal", 0))
	attempts = int(d.get("attempts", 0))
	rain_gmin = float(d.get("rain_gmin", 0.0))
	if cooking != null:
		cooking.load_save(d.get("cooking", {}))
	if work != null:
		work.load_save(d.get("work", {}))
	relight_left_s = -1.0
	changed.emit()
	return true


## Loads `d` (load_save) and catches up to game minute `now` at rate 1.0
## with no rain (09 §3.1: the weather while away is ignored; cooking
## finishes or chars by the minutes). False when the save is refused.
func restore(d: Dictionary, item_of: Callable, now: float) -> bool:
	if not load_save(d, item_of):
		return false
	advance_to(now)
	return true


func _burn_tinder(left: float, rate: float) -> float:
	var need := float(tinder[1]) / rate
	if left < need:
		tinder[1] = float(tinder[1]) - left * rate
		return 0.0
	tinder = []
	return left - need


## Burns the next piece (tinder, kindling, then fuel); the minutes left.
func _burn_next(left: float, rate: float) -> float:
	if not tinder.is_empty():
		return _burn_tinder(left, rate)
	var is_fuel := kindling.is_empty()
	var pile := fuel if is_fuel else kindling
	if pile.is_empty():
		return left
	var piece: Array = pile[0]
	var need := float(piece[1]) / rate
	var used := minf(left, need) * rate
	if is_fuel and piece[2] == FUEL:
		burned_f_gmin += used
	if left < need:
		piece[1] = float(piece[1]) - used
		return 0.0
	pile.pop_front()
	return left - need


## The entry of `table` for heat level `lv`, the last one above its end.
static func _per_level(table: Array, lv: int) -> float:
	return float(table[clampi(lv, 0, table.size() - 1)])


func _go_out() -> void:
	state = State.OUT
	var made := floori(burned_f_gmin / float(_cfg.charcoal_per_gmin) + 1e-6)
	charcoal = mini(charcoal + made, int(_cfg.charcoal_max))
	burned_f_gmin = 0.0
	relight_left_s = -1.0
