class_name WorldMatch
extends RefCounted
## Tells saves from another world apart. A save keeps the SHA-256 of the world
## file its places or numbers refer to; when the world was generated anew,
## heights and tree numbers in the save no longer fit.

const HEIGHTS := "height.bin"
const TREES := "trees/index.json"
## How far above the ground a place from another world is put.
const LIFT_M := 0.1


## The id of `file_name` in `world` to keep in a save; "" when unknown.
static func id(world: WorldData, file_name: String) -> String:
	return str(world.hashes.get(file_name, ""))


## The id of the object file of `region`; "" when the world has none.
static func region_id(world: WorldData, region: Vector2i) -> String:
	var files: Dictionary = world.index_of("regions").get("files", {})
	var entry: Dictionary = files.get("%d_%d.json" % [region.x, region.y], {})
	return str(entry.get("sha256", ""))


## Engine position for the saved map position `p` ([x, y, z]). `ground` is the HEIGHTS id
## it was saved with: when that is another one, the place is put on today's
## ground, or it could lie inside a hill or high in the air.
static func place(world: WorldData, p: Array, ground: String) -> Vector3:
	var at := world.map_to_world(Vector3(float(p[0]), float(p[1]), float(p[2])))
	if ground != id(world, HEIGHTS):
		at.y = world.height_at(at.x, at.z) + LIFT_M
	return at
