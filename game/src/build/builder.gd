class_name Builder
extends RefCounted
## Finds where the piece in the player's hands goes (BuildSnap) in the
## running game: its ground, water and ways, and who or what stands there.

## Layers: 2 world, 3 player pieces, 5 trees, 6 the player, 7 animals.
const TREES := 1 << 4
const PLAYER := 1 << 5
const IN_THE_WAY := 1 << 1 | 1 << 2 | TREES | PLAYER | 1 << 6
## A piece may touch its surroundings this much (m).
const SLACK_M := 0.12

var snap := BuildSnap.new()
## The place found last, or null.
var spot: BuildSnap.Spot
var turns := 0

var _game: Game
var _buildings: BuildSystem


func setup(game: Game, buildings: BuildSystem) -> void:
	_game = game
	_buildings = buildings
	snap.height_at = game.world.height_at
	snap.depth_at = game.water.depth_at
	snap.barred = _barred


## The place for `def` when one looks from `eye` to `end`, as Placement.snap
## wants it: [place, reason] or [].
func place_for(eye: Vector3, end: Vector3, hit: bool, turned: int, def: PieceDef) -> Array:
	turns = turned
	spot = snap.find(_buildings.structures, _buildings.support, def, eye, end, turned, hit)
	return [] if spot == null else [spot.pose, spot.reason]


## Why a piece of `def` cannot stand at `pose`: a way, or something there.
func _barred(def: PieceDef, pose: Transform3D) -> String:
	if def.support_base > 0.0 and _on_a_way(pose):
		return "ghost.road"
	var space := _game.get_world_3d().direct_space_state
	for part in PieceShapes.of(def):
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = part[0]
		q.margin = -SLACK_M
		if q.shape is BoxShape3D:
			q.margin = 0.0
			var box := BoxShape3D.new()
			box.size = ((q.shape as BoxShape3D).size - Vector3.ONE * SLACK_M).max(
				Vector3.ONE * 0.02
			)
			q.shape = box
		q.transform = pose * (part[1] as Transform3D)
		q.collision_mask = IN_THE_WAY
		q.exclude = _buildings.bodies()
		for found in space.intersect_shape(q, 4):
			var layer := (found.collider as CollisionObject3D).collision_layer
			if layer & PLAYER != 0:
				return "ghost.occupied"
			return "ghost.tree" if layer & TREES != 0 else BuildSnap.BLOCKED
	return ""


## Whether a foundation at `pose` would lie on a road or a path.
func _on_a_way(pose: Transform3D) -> bool:
	var spots := _game.get_node_or_null("ResourceSpots") as GameSpots
	if spots == null:
		return false
	for at: Vector3 in [Vector3.ZERO, Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1)]:
		if spots.layer_at.call(pose * at) == &"":
			return true
	return spots.layer_at.call(pose * Vector3(-1, 0, -1)) == &""
