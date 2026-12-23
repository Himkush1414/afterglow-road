class_name GameSpots
extends ResourceSpots
## The resource spots of the running game (and, as a second field that reaches
## farther, the nodes the world files place): the ground from the plant field's
## layers, water, clock and weather from the game, cells around the player,
## and yields put into the player's inventory (what finds no room goes down
## at the spot).

## Tuning groups, each a field of its own and a section of the save.
const SPOTS := "spots"
const NODES := "nodes"
const REFRESH_S := 2.0

var _game: Game
var _ground: GrassField
var _refresh_s := 0.0
var _section := ""
## Region -> {cell: placed spots}, of the regions read so far.
var _placed := {}


## Adds the spots and the placed nodes to `game` when the content has them;
## returns the spots (or null).
static func add_to(game: Game) -> GameSpots:
	_add(game, NODES)
	return _add(game, SPOTS)


static func _add(game: Game, group: String) -> GameSpots:
	var cfg := ContentDB.tuning(group)
	if cfg.is_empty():
		return null
	var s := GameSpots.new()
	s.name = "Resource" + group.capitalize()
	s._game = game
	s._section = group
	if group == NODES:
		s.placed_in = s._nodes_in
	s._ground = GrassField.new()
	var plants := ContentDB.tuning("grass")
	if (
		plants.is_empty()
		or not s._ground.configure(game.world, plants, ContentDB.tuning("terrain"), 1.0)
	):
		Log.warn("spots", "no ground layers: %s" % "; ".join(s._ground.errors))
		s._ground.free()
		s.free()
		return null
	s.layer_at = s._ground.main_layer
	s.depth_of = game.water.depth_at
	s.minute_now = func() -> float: return game.clock.now_gmin
	s.condition_met = s._holds
	if not s.setup(game.world, cfg):
		Log.warn("spots", "; ".join(s.errors))
	s.yielded.connect(
		func(stacks: Array[ItemStack], at: Vector3) -> void: hand_over(game, stacks, at)
	)
	game.add_child(s)
	SaveGame.register_section(group, s.to_save, s.load_save)
	return s


func _exit_tree() -> void:
	if _section != "":
		SaveGame.unregister_section(_section)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_ground):
		_ground.free()


func _physics_process(delta: float) -> void:
	if _game.player == null or _game.player.motor == null:
		return
	follow(_game.player.motor.global_position)
	_refresh_s -= delta
	if _refresh_s <= 0.0:
		_refresh_s = REFRESH_S
		refresh()


## The nodes the region files place in `cell`; null while one of its regions
## is not loaded. A node is known by its place, so a world made anew does not
## mix them up.
func _nodes_in(cell: Vector2i) -> Variant:
	var cell_m := float(_cfg.cell_m)
	var out: Array[Dictionary] = []
	var seen := {}
	for corner: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2(0, 1), Vector2.ONE]:
		var at := (Vector2(cell) + corner * 0.999) * cell_m
		var region := WorldData.region_of_map(_world.world_to_map(Vector3(at.x, 0.0, at.y)))
		if seen.has(region):
			continue
		seen[region] = true
		if not _placed.has(region) and not _read_region(region):
			return null
		out.append_array(_placed[region].get(cell, []))
	return out


func _read_region(region: Vector2i) -> bool:
	var node := _game.streamer.region_node(region)
	if node == null or node.state != Region.State.ACTIVE:
		return false
	var cells := {}
	var nodes: Dictionary = node.objects.get("node", {})
	for kind: String in nodes:
		for row: Array in nodes[kind]:
			var at := _world.map_to_world(Vector3(float(row[1]), 0.0, float(row[3])))
			at.y = _world.height_at(at.x, at.z)
			if _kinds.has(kind) and _kinds[kind].dry:
				at = ashore(at)
			var id := "%s:%d:%d" % [kind, roundi(float(row[1])), roundi(float(row[3]))]
			var size := float(posmod(hash(id), 1000)) / 999.0
			var spot := {"id": id, "kind": kind, "at": at, "size": size}
			spot.yaw = deg_to_rad(float(row[4]))
			var cell := Vector2i((Vector2(at.x, at.z) / float(_cfg.cell_m)).floor())
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(spot)
	_placed[region] = cells
	return true


## The conditions drops can name: dry ground, wet ground.
func _holds(condition: String) -> bool:
	var wet := _game.weather.ground_wetness
	match condition:
		"dry":
			return wet < 0.3
		"rain":
			return wet > 0.6
	return false


## Puts `stacks` into the player's inventory; what finds no room lies at `at`.
static func hand_over(game: Game, stacks: Array[ItemStack], at: Vector3) -> void:
	var p := game.player
	var full := false
	for s in stacks:
		var n := s.n
		p.inventory.take(s, true)
		if s.n < n:
			p.message.emit("msg.gain", {"n": n - s.n, "item": p.tr(s.def.name_key)})
		if s.n > 0:
			full = true
			var w := WorldItem.new()
			w.setup(s)
			w.by_player = true
			w.dropped_gmin = game.clock.now_gmin
			p.place_item.call(w, Transform3D(Basis.IDENTITY, at))
	if full:
		p.message.emit("msg.no_room", {})
