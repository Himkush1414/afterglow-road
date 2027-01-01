class_name Ignition
extends RefCounted
## Lighting a fire (09 §3.2): per igniter a hold time and a base chance in
## percent; then, in this order, wind (hold time × (1 + wind_hold·w_eff),
## wind_points off per m/s above wind_free_ms), a wet lay (× (1 − wet·
## wetness), the tinder's own wet factor), rain on the lay above rain_above
## (− rain_points) and the tinder's points; clamped to min..max_chance.
## An igniter with "bare" needs no tinder, at bare_points less.
## The carried flame: a carry_item held to a burning fire for carry_hold_s
## burns for carry_gmin game minutes and is the igniter `flame`.

const FIELDS := [
	"igniters",
	"tinders",
	"wind_hold",
	"wind_free_ms",
	"wet",
	"rain_above",
	"rain_points",
	"min_chance",
	"max_chance",
	"tinder_loss",
	"flame",
	"carry_item",
	"carry_hold_s",
	"carry_gmin",
]

var errors: PackedStringArray = []

var _cfg := {}


## Reads the "ignition" tuning; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for f: String in FIELDS:
		if not cfg.has(f):
			errors.append("ignition: missing %s" % f)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


## True when `id` is an igniter (the carried-flame id included).
func is_igniter(id: String) -> bool:
	return (_cfg.get("igniters", {}) as Dictionary).has(id)


## Every igniter item and every tinder the rules name.
func igniter_ids() -> Array:
	return (_cfg.get("igniters", {}) as Dictionary).keys()


func tinder_ids() -> Array:
	return (_cfg.get("tinders", {}) as Dictionary).keys()


## What tinder `id` adds to the chance, in percent.
func tinder_points(id: String) -> float:
	return float((_cfg.get("tinders", {}) as Dictionary).get(id, {}).get("points", 0.0))


## The id that stands for a burning torch or stick.
func flame() -> String:
	return str(_cfg.get("flame", ""))


## The igniter in hand at game minute `now`: a stack that burns
## (lit_until > now) is the carried flame; an igniter item needs durability
## left; anything else gives "".
func igniter_of(s: ItemStack, now: float) -> String:
	if s == null:
		return ""
	if s.lit_until > now:
		return flame()
	var id := str(s.def.id)
	if id != flame() and is_igniter(id) and s.dur != 0:
		return id
	return ""


## Whether igniter `id` has a flame that lights thin wood without any tinder.
func bare(id: String) -> bool:
	return bool(
		((_cfg.get("igniters", {}) as Dictionary).get(id, {}) as Dictionary).get("bare", false)
	)


## Pays one attempt with the held igniter `s` (09 §3.2): one durability (a
## match, a use); of a "single" igniter the stack loses one; the carried
## flame and other items without durability cost nothing. True when the
## igniter is used up and must be removed (12 §5).
## The stamina cost is the caller's (`stamina()`).
func pay(s: ItemStack, now: float) -> bool:
	if s.lit_until > now:
		return false
	var row: Dictionary = (_cfg.igniters as Dictionary).get(str(s.def.id), {})
	if bool(row.get("single", false)):
		if s.n > 1:
			s.n -= 1
			return false
		return true
	if s.dur < 0:
		return false
	s.dur = maxi(s.dur - 1, 0)
	return s.dur == 0


## Real seconds `carry_item` is held to a fire to take its flame.
func carry_hold_s() -> float:
	return float(_cfg.get("carry_hold_s", 0.0))


## Whether the held stack `s` can take a flame from `fire` at game minute
## `now`: it is the carry item, it does not burn yet, the fire burns.
func can_take_flame(s: ItemStack, fire: FireSource, now: float) -> bool:
	return (
		s != null
		and fire != null
		and str(s.def.id) == str(_cfg.get("carry_item", ""))
		and s.lit_until <= now
		and fire.state == FireSource.State.BURNING
	)


## Lights one unit of `s` at game minute `now` for carry_gmin: a single unit
## is lit in place and returned; from a larger stack one lit unit is split
## off and returned (the caller puts it in hand).
func take_flame(s: ItemStack, now: float) -> ItemStack:
	var lit := s if s.n == 1 else s.split(1)
	lit.lit_until = now + float(_cfg.get("carry_gmin", 0.0))
	return lit


## Real seconds the light action is held with `igniter` in wind `w_eff`.
func hold_s(igniter: String, w_eff: float) -> float:
	var row: Dictionary = (_cfg.igniters as Dictionary).get(igniter, {})
	return float(row.get("hold_s", 0.0)) * (1.0 + float(_cfg.wind_hold) * maxf(w_eff, 0.0))


## Stamina an attempt with `igniter` costs.
func stamina(igniter: String) -> float:
	return float(((_cfg.igniters as Dictionary).get(igniter, {}) as Dictionary).get("stamina", 0.0))


## Success chance in percent with `igniter`, wind `w_eff` (m/s), lay
## `wetness` (0..1), `rain_load` on the lay and the lay's `tinder` id
## (unknown tinder: no points, the general wet factor). 0 for an unknown
## igniter.
func chance(
	igniter: String, w_eff: float, wetness: float, rain_load: float, tinder: String
) -> float:
	var row: Dictionary = (_cfg.igniters as Dictionary).get(igniter, {})
	if row.is_empty():
		return 0.0
	var t: Dictionary = (_cfg.tinders as Dictionary).get(tinder, {})
	var c := float(row.chance)
	c -= float(row.wind_points) * maxf(0.0, w_eff - float(_cfg.wind_free_ms))
	c *= 1.0 - float(t.get("wet", _cfg.wet)) * clampf(wetness, 0.0, 1.0)
	if rain_load > float(_cfg.rain_above):
		c -= float(_cfg.rain_points)
	c += float(t.get("points", 0.0)) if tinder != "" else -float(_cfg.get("bare_points", 0.0))
	return clampf(c, float(_cfg.min_chance), float(_cfg.max_chance))


## Chance (0..1) that a failed attempt also loses the tinder.
func tinder_loss() -> float:
	return float(_cfg.get("tinder_loss", 0.0))
