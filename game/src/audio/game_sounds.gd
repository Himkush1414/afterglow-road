class_name GameSounds
extends Node
## Gives the running game's events their sounds (19 §2.3, §2.5).

const COVER_M := 10.0

var steps := StepSounds.new()
var work := WorkSounds.new()

var _game: Game


## Adds the sounds to `game` once its player is there; a new player replaces
## the old one's.
static func join(game: Game) -> void:
	var old := game.get_node_or_null("GameSounds")
	if old != null:
		old.free()
	var cfg := ContentDB.tuning("audio")
	if cfg.is_empty():
		return
	var s := GameSounds.new()
	s.name = "GameSounds"
	s._game = game
	game.add_child(s)
	s._hear_steps(cfg.get("steps", {}))
	s._hear_work(cfg.get("work", {}))
	s._hear_weather(cfg.get("ambience", {}))
	s._hear_fires(cfg.get("fire", {}))
	s._hear_water(cfg.get("water", {}))
	s._hear_birds(String(cfg.get("birds_up", "")))


func _process(delta: float) -> void:
	steps.swim(delta)


func _hear_steps(cfg: Dictionary) -> void:
	var p := _game.player
	var spots := _game.get_node_or_null("ResourceSpots") as GameSpots
	if spots != null:
		steps.layer_at = spots.layer_at
	if steps.setup(cfg, p.motor) and p.body != null:
		p.body.sway.foot_down.connect(steps.foot_down)


func _hear_work(cfg: Dictionary) -> void:
	work.setup(cfg)
	work.follow(_game.player)
	for n in _game.find_children("*", "BaseButton", true, false):
		work.meet(n)
	for n in _game.find_children("*", "RigidBody3D", true, false):
		work.meet(n)
	var buildings := _game.get_node_or_null("Camp/Buildings")
	if buildings != null:
		work.meet(buildings)
		for n in buildings.find_children("*", "StaticBody3D", true, false):
			work.meet(n)
	get_tree().node_added.connect(work.meet)


## `id`: the sound of a group of small birds taking off.
func _hear_birds(id: String) -> void:
	var birds := _game.get_node_or_null("GroundBirds") as GroundBirds
	if birds != null and not id.is_empty():
		birds.flushed.connect(func(at: Vector3) -> void: Audio.play(StringName(id), at))


func _hear_weather(cfg: Dictionary) -> void:
	var a := Ambience.new()
	a.name = "Ambience"
	add_child(a)
	if not a.setup(cfg):
		return
	a.scene_now = _scene.bind(cfg.needle_biomes)
	_game.lightning.thunder.connect(a.thunder)


## What the ambience depends on, at the player.
func _scene(needle_biomes: Array) -> Ambience.Scene:
	var p := _game.player
	var pos := p.motor.global_position
	var s := Ambience.Scene.new()
	if _game.wind.is_configured():
		s.wind_ms = _game.wind.speed_at(pos)
		s.exposure = _game.wind.exposure_at(pos)
	s.rain = _game.rain.intensity
	s.time_h = fposmod(_game.clock.now_gmin / 60.0, 24.0)
	var shelter: Array = p.shelter_at.call(pos)
	s.roof = shelter[0]
	s.enclosure = shelter[1]
	if _game.world.is_loaded():
		s.cover = _cover(pos)
		s.needles = float(_game.world.biome_at(pos.x, pos.z)) in needle_biomes
	s.grass = 1.0 if steps.layer_at.call(pos) == &"grass_meadow" else 0.3
	return s


## Tree cover around `pos`: here and at four points COVER_M away.
func _cover(pos: Vector3) -> float:
	var sum := _game.world.tree_cover_at(pos.x, pos.z)
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		sum += _game.world.tree_cover_at(pos.x + way.x * COVER_M, pos.z + way.y * COVER_M)
	return sum / 5.0


func _hear_fires(cfg: Dictionary) -> void:
	var f := FireSounds.new()
	f.name = "FireSounds"
	add_child(f)
	if not f.setup(cfg):
		return
	f.ear = func() -> Vector3: return _game.player.motor.global_position
	for n in get_tree().get_nodes_in_group(FireSource.GROUP):
		f.meet(n)
	get_tree().node_added.connect(f.meet)


func _hear_water(cfg: Dictionary) -> void:
	var w := WaterSounds.new()
	w.name = "WaterSounds"
	add_child(w)
	if w.setup(cfg):
		w.kind_at = _game.water.kind_at
		for f: Dictionary in _game.water.falls:
			w.falls.append(f.at - Vector3(0.0, float(f.drop_m), 0.0))
		w.ear = func() -> Vector3: return _game.player.motor.global_position
