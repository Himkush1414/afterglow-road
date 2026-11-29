class_name ItemRules
extends RefCounted
## Loose-item rules of a region (12 §12, Q-150) on region save entries
## (04 §3.3 `items`, positions in map coordinates): a player-dropped item
## outside every home radius disappears `item_expiry_gdays` after it was
## dropped; over `region_item_cap` the oldest player-dropped items outside
## every home radius go first; generator-placed items (by_player false) and
## items within a home radius are never removed. Numbers: the "inventory"
## tuning group.

const KEYS: Array[String] = ["item_expiry_gdays", "home_radius_m", "region_item_cap"]
const GMIN_PER_GDAY := 1440.0


## Whether `entry` is near any of `homes` (map positions).
static func at_home(entry: Dictionary, homes: Array, cfg: Dictionary) -> bool:
	var at := (entry.get("xform", Transform3D.IDENTITY) as Transform3D).origin
	var r := float(cfg.home_radius_m)
	for h: Vector3 in homes:
		if Vector2(at.x - h.x, at.z - h.z).length() <= r:
			return true
	return false


## Whether `entry` has expired at `now_gmin`.
static func expired(entry: Dictionary, now_gmin: float, homes: Array, cfg: Dictionary) -> bool:
	if not bool(entry.get("by_player", false)) or at_home(entry, homes, cfg):
		return false
	var age := now_gmin - float(entry.get("dropped_gmin", 0.0))
	return age >= float(cfg.item_expiry_gdays) * GMIN_PER_GDAY


## The entries that stay: expired ones removed, then the oldest removable
## ones until the cap holds (or nothing removable is left).
static func apply(entries: Array, now_gmin: float, homes: Array, cfg: Dictionary) -> Array:
	var kept := entries.filter(
		func(e: Dictionary) -> bool: return not expired(e, now_gmin, homes, cfg)
	)
	var over := kept.size() - int(cfg.region_item_cap)
	if over <= 0:
		return kept
	var removable := kept.filter(
		func(e: Dictionary) -> bool:
			return bool(e.get("by_player", false)) and not at_home(e, homes, cfg)
	)
	removable.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("dropped_gmin", 0.0)) < float(b.get("dropped_gmin", 0.0))
	)
	var gone := {}
	for e: Dictionary in removable.slice(0, over):
		gone[e.get("uid", 0)] = true
	return kept.filter(func(e: Dictionary) -> bool: return not gone.has(e.get("uid", 0)))
