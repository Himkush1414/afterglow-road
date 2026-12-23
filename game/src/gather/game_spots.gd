class_name GameSpots
extends ResourceSpots
## The resource spots of the running game: the ground from the plant field's
## layers, water, clock and weather from the game, cells around the player,
## and yields put into the player's inventory (what finds no room goes down
## at the spot).

const SECTION := "spots"
const REFRESH_S := 2.0

var _game: Game
var _ground: GrassField
var _refresh_s := 0.0


## Adds the spots to `game` when the content has them; null otherwise.
static func add_to(game: Game) -> GameSpots:
	var cfg := ContentDB.tuning("spots")
	if cfg.is_empty():
		return null
	var s := GameSpots.new()
	s.name = "ResourceSpots"
	s._game = game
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
	SaveGame.register_section(SECTION, s.to_save, s.load_save)
	return s


func _exit_tree() -> void:
	SaveGame.unregister_section(SECTION)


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
