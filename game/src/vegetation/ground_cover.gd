class_name GroundCover
extends RefCounted
## Everything small that grows or lies on the ground of the running game.

## Further fields besides "grass", made when the content has them.
const MORE: Array[String] = ["turf", "litter", "bloom", "field_bloom", "undergrowth"]
## Rocks are looked for up to this height above the ground.
const ROCK_M := 14.0


## Adds the fields to `game` (06 §B: radius, density and level of detail from
## the quality preset, water depth from the water), keeps them off the rocks
## and lets them bend round those who walk. Returns the field of the grass.
static func add_to(game: Game) -> GrassField:
	var fields: Array[GrassField] = []
	for key: String in ["grass"] + MORE:
		if key == "grass" or not ContentDB.tuning(key).is_empty():
			fields.append(
				GrassField.create(key, game.world, game.water.depth_at, game.terrain.macro_texture)
			)
			game.add_child(fields.back())
	RockGaps.follow(game.streamer, game.world, fields)
	game.add_child(PlantBenders.create(fields, _feet.bind(game), _animals.bind(game)))
	game.add_child(LilyField.create(game.world, game.water))
	var small := ContentDB.tuning("flutterers")
	if not small.is_empty():
		var biomes := PackedInt32Array(small.biomes as Array)
		var over := _dry_land.bind(game, biomes)
		var on := _lively.bind(game, small)
		game.add_child(Flutterers.create(small, on, over, game.world.height_at))
	var birds := ContentDB.tuning("ground_birds")
	if not birds.is_empty():
		var open_land := _open_land.bind(game, PackedInt32Array(birds.biomes as Array))
		var by_day := _lively.bind(game, birds)
		game.add_child(GroundBirds.create(birds, by_day, open_land, _top.bind(game)))
	return fields[0]


## Whether `at` lies in one of `biomes` and not in water.
static func _dry_land(at: Vector3, game: Game, biomes: PackedInt32Array) -> bool:
	return (
		biomes.has(game.world.biome_at(at.x, at.z))
		and game.water.depth_at(Vector3(at.x, game.world.height_at(at.x, at.z), at.z)) <= 0.0
	)


## The same, clear of trees.
static func _open_land(at: Vector3, game: Game, biomes: PackedInt32Array) -> bool:
	return _dry_land(at, game, biomes) and game.world.tree_cover_at(at.x, at.z) < 0.3


## Height of the ground, or of the rock that lies on it, at engine x and z.
static func _top(x: float, z: float, game: Game) -> float:
	var y := game.world.height_at(x, z)
	var q := PhysicsRayQueryParameters3D.create(
		Vector3(x, y + ROCK_M, z), Vector3(x, y, z), Region.CLIFF_LAYERS
	)
	var hit := game.get_world_3d().direct_space_state.intersect_ray(q)
	return y if hit.is_empty() else float(hit.position.y)


## By day, dry, and with little wind.
static func _lively(game: Game, cfg: Dictionary) -> bool:
	if game.clock.sun_elevation_deg(fmod(game.clock.now_gmin / 60.0, 24.0)) < 6.0:
		return false
	if game.rain.is_configured() and game.rain.intensity > 0.0:
		return false
	return not game.wind.is_configured() or game.wind.base < float(cfg.wind_max_ms)


static func _feet(game: Game) -> Vector3:
	var p := game.player
	return p.motor.global_position if p != null and p.motor != null else Vector3.INF


static func _animals(game: Game) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var all := game.get_node_or_null("Animals") as Animals
	if all != null:
		for a in all.list():
			out.append(a.global_position)
	return out
