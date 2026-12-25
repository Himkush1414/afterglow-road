class_name BuildWork
extends Node3D
## Taking pieces of buildings down (16 §2.6): with a hammer in the hand the
## piece one looks at is marked, and holding the secondary action on it for
## NEED_S knocks it loose. All that was paid for it comes back.

## `piece` was taken down at `place`.
signal taken(piece: Structure.Piece, place: Transform3D)

const NEED_S := 1.5
const REACH_M := 4.0
const TOOL := &"hammer"
## Layers: 2 world, 3 player pieces.
const SOLID := 1 << 1 | 1 << 2

var buildings: BuildSystem
## [structure, piece] one looks at with a hammer, or [].
var target := []
## Seconds spent on `target`; below 0 while not at work.
var spent_s := -1.0

var _game: Game
var _offer := Interactable.new()
var _mark := MeshInstance3D.new()


func setup(game: Game, system: BuildSystem) -> void:
	_game = game
	buildings = system
	_offer.hold_key = "prompt.take_apart"
	_offer.hold_intent = &"secondary"
	_mark.top_level = true
	_mark.visible = false
	add_child(_mark)
	add_child(_offer)


func _physics_process(delta: float) -> void:
	var p := _game.player if _game != null else null
	if p == null or p.interactor == null or p.cam == null:
		return
	advance(delta, _looked_at(p))
	_show(p)


## The secondary action went down (`on`) or up; whether it is for a piece.
func press(on: bool) -> bool:
	if not on:
		_stop()
		return false
	if target.is_empty():
		return false
	spent_s = 0.0
	if _game != null:
		_game.player.tools.press()
	return true


## The intent that works on the piece in view of the hammer, or &"".
func hold_intent() -> StringName:
	return &"" if target.is_empty() else _offer.hold_intent


## Goes on for `delta` seconds with `now` in view ([structure, piece] or []).
func advance(delta: float, now: Array) -> void:
	if now != target:
		target = now
		_stop()
	if spent_s < 0.0:
		return
	spent_s += delta
	if spent_s < NEED_S:
		return
	var s: Structure = target[0]
	var piece: Structure.Piece = target[1]
	var place := s.world_place(piece.key, piece.dir)
	target = []
	_stop()
	buildings.remove(s, piece)
	taken.emit(piece, place)


func _stop() -> void:
	if spent_s >= 0.0 and _game != null:
		_game.player.tools.release()
	spent_s = -1.0


func _looked_at(p: Player) -> Array:
	var tool := p.held_stack.def.tool if p.held_stack != null else null
	if tool == null or tool.tool_class != TOOL or p.placing() or not UiState.playing():
		return []
	var from := p.cam.global_position
	var to := from + p.cam.aim_dir() * REACH_M
	var ray := PhysicsRayQueryParameters3D.create(from, to, SOLID)
	ray.exclude = p.interactor.exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return [] if hit.is_empty() else buildings.piece_of(hit.collider, hit.shape)


## Marks the piece, says what can be done and how far it is.
func _show(p: Player) -> void:
	var prompt := _game.prompt
	_mark.visible = not target.is_empty()
	if prompt == null:
		return
	if target.is_empty():
		if prompt.focused == _offer:
			prompt.show_focus(p.interactor.focused)
		return
	var piece: Structure.Piece = target[1]
	_mark.mesh = BuildSystem.mesh_of(piece.def)
	_mark.material_override = Interactable.highlight_material()
	_mark.global_transform = (target[0] as Structure).world_place(piece.key, piece.dir)
	if (
		prompt.focused == null
		or (prompt.focused == _offer and _offer.name_key != piece.def.name_key)
	):
		_offer.name_key = piece.def.name_key
		prompt.show_focus(_offer)
	if spent_s >= 0.0:
		var left := 1.0 - spent_s / NEED_S
		prompt.life.show_target({"name_key": "", "left": left}, 0.0)  # the prompt has the name
