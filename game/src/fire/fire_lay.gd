class_name FireLay
extends RefCounted
## Makes a fire ready to light from what is in the bag (09 §3.1): the kindling
## and the best tinder go in by themselves, and what is missing gets a name.


## Text key of what `f` lacks and `inv` does not have either: "" when it can be
## lit, else fire.needs_kindling or fire.needs_tinder. `bare`: it is lit with a
## flame that needs no tinder where there is thin wood.
static func missing(f: FireSource, inv: Inventory, bare := false) -> String:
	var kindled := not f.kindling.is_empty() or not f.fuel.is_empty()
	if not kindled and f.classes.has(String(FireSource.KINDLING)):
		if _slot_of(inv, FireSource.KINDLING, null) < 0:
			return "fire.needs_kindling"
	if f.tinder.is_empty() and _slot_of(inv, FireSource.TINDER, null) < 0:
		if not bare:
			return "fire.needs_tinder"
		if f.kindling.is_empty() and _slot_of(inv, FireSource.KINDLING, null) < 0:
			return "fire.needs_kindling"
	return ""


## Lays `f` with all it takes, from nothing (developer mode).
static func give(f: FireSource) -> void:
	for lay: Array in [
		[FireSource.TINDER, f.tinder.is_empty(), 1],
		[FireSource.KINDLING, f.kindling.is_empty(), 3],
		[FireSource.FUEL, f.fuel.is_empty(), 2]
	]:
		if not lay[1]:
			continue
		for id: String in ContentDB.ids("items"):
			var def := ContentDB.item(StringName(id))
			if def.fuel_class == lay[0] and def.fuel_gmin > 0.0:
				for n: int in lay[2]:
					f.add(def)
				break


## Puts into `f` what it lacks from `inv`: kindling when it has none, and the
## tinder `ign` likes best.
static func fill(f: FireSource, inv: Inventory, ign: Ignition) -> void:
	if f.kindling.is_empty():
		while _put(f, inv, _slot_of(inv, FireSource.KINDLING, null)):
			pass
	if f.tinder.is_empty():
		_put(f, inv, _slot_of(inv, FireSource.TINDER, ign))


## The bag slot of something that lights a fire at game minute `now`, or -1.
static func igniter_slot(inv: Inventory, ign: Ignition, now: float) -> int:
	for i in inv.slots.size():
		if inv.slots[i] != null and ign.igniter_of(inv.slots[i], now) != "":
			return i
	return -1


## What a message about `key` names: {"items": "dry grass, bark"}.
static func words(key: String, ign: Ignition) -> Dictionary:
	var ids := ign.igniter_ids() if key == "fire.needs_igniter" else ign.tinder_ids()
	var names: PackedStringArray = []
	for id: String in ids:
		var def := ContentDB.item(StringName(id))
		if def != null:
			names.append(TranslationServer.translate(def.name_key).to_lower())
	return {"items": ", ".join(names)}


static func _put(f: FireSource, inv: Inventory, slot: int) -> bool:
	if slot < 0 or f.add((inv.slots[slot] as ItemStack).def) != FireSource.OK:
		return false
	inv.remove(slot, 1)
	return true


## The slot with a piece of fuel class `cls`; with `ign` the tinder with the
## most points, else the first.
static func _slot_of(inv: Inventory, cls: StringName, ign: Ignition) -> int:
	var best := -1
	var most := -INF
	for i in inv.slots.size():
		var s: ItemStack = inv.slots[i]
		if s == null or s.def.fuel_class != cls or s.def.fuel_gmin <= 0.0:
			continue
		var points := ign.tinder_points(str(s.def.id)) if ign != null else 0.0
		if points > most:
			most = points
			best = i
	return best
