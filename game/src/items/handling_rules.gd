class_name HandlingRules
extends RefCounted
## Throw, drop and impact rules (12 §3, 07 §3.3) for held and carried
## objects. Numbers: the "handling" tuning group.

enum Sound { NONE, SOFT, MEDIUM, HARD }

const KEYS: Array[String] = [
	"throw_min_ms",
	"throw_max_ms",
	"throw_full_s",
	"throw_ref_kg",
	"throw_mass_min",
	"throw_up_deg",
	"drop_ahead_m",
	"drop_ms",
	"impact_hp_per_j",
	"impact_sound_j",
	"hold_max_kg",
]


## Missing keys of `cfg` (empty when complete).
static func missing(cfg: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in KEYS:
		if not cfg.has(key):
			out.append("handling: missing %s" % key)
	return out


## Release speed for a hold of `hold_s` seconds and an object of `mass_kg`:
## v_hold (min..max over the full hold time) × clamp(ref / mass, min, 1).
static func throw_speed(hold_s: float, mass_kg: float, cfg: Dictionary) -> float:
	var share := clampf(hold_s / float(cfg.throw_full_s), 0.0, 1.0)
	var v := lerpf(float(cfg.throw_min_ms), float(cfg.throw_max_ms), share)
	var factor := clampf(
		float(cfg.throw_ref_kg) / maxf(mass_kg, 1e-3), float(cfg.throw_mass_min), 1.0
	)
	return v * factor


## Throw direction: the view direction `forward` (unit) raised by the throw
## angle toward up.
static func throw_direction(forward: Vector3, cfg: Dictionary) -> Vector3:
	var side := forward.cross(Vector3.UP)
	if side.length() < 1e-4:
		return forward
	return forward.rotated(side.normalized(), deg_to_rad(float(cfg.throw_up_deg))).normalized()


## Where a dropped object starts: `drop_ahead_m` ahead of `chest` along the
## horizontal view direction, moving forward at `drop_ms`. Returns
## [position, velocity].
static func drop_start(chest: Vector3, forward: Vector3, cfg: Dictionary) -> Array:
	var flat := Vector3(forward.x, 0.0, forward.z)
	flat = flat.normalized() if flat.length() > 1e-4 else Vector3.FORWARD
	return [chest + flat * float(cfg.drop_ahead_m), flat * float(cfg.drop_ms)]


static func impact_energy(mass_kg: float, speed_ms: float) -> float:
	return 0.5 * mass_kg * speed_ms * speed_ms


## Damage to breakables and animals for an impact of `energy_j`.
static func impact_damage(energy_j: float, cfg: Dictionary) -> float:
	return energy_j * float(cfg.impact_hp_per_j)


## Sound class of an impact: below the first threshold none, then soft,
## medium, hard.
static func impact_sound(energy_j: float, cfg: Dictionary) -> Sound:
	var t: Array = cfg.impact_sound_j
	if energy_j >= float(t[2]):
		return Sound.HARD
	if energy_j >= float(t[1]):
		return Sound.MEDIUM
	if energy_j >= float(t[0]):
		return Sound.SOFT
	return Sound.NONE
