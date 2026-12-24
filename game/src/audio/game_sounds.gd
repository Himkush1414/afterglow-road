class_name GameSounds
extends Node
## Gives the running game's events their sounds (19 §2.3, §2.5).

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
	get_tree().node_added.connect(work.meet)
