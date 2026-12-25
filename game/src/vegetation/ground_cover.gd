class_name GroundCover
extends RefCounted
## Everything small that grows or lies on the ground of the running game.

## Further fields besides "grass", made when the content has them.
const MORE: Array[String] = ["turf", "litter", "bloom"]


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
	return fields[0]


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
