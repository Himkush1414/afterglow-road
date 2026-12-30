class_name WorkSounds
extends RefCounted
## The sounds of what the player does and what comes of it (19 §2.3): swings
## and hits, shots, igniters, things that fall, trees that go down, buildings and
## their doors, taking, wearing, eating and buttons. Event names: the "work"
## object of the "audio" tuning; a name that is missing there is silent.

## Quieter than the event by how soft a thing lands (HandlingRules.Sound).
const IMPACT_DB := {
	HandlingRules.Sound.SOFT: -9.0, HandlingRules.Sound.MEDIUM: -3.0, HandlingRules.Sound.HARD: 0.0
}
## Marks a node whose signals are heard already.
const HEARD := &"heard"

var _cfg := {}


func setup(cfg: Dictionary) -> void:
	_cfg = cfg


## Listens to what the player `p` does.
func follow(p: Player) -> void:
	p.tools.swing.began.connect(_on_swing.bind(p.get_tree()))
	p.tools.landed.connect(on_hit)
	p.tools.arms.released.connect(on_shot)
	p.message.connect(_on_message)
	p.equipment.changed.connect(func() -> void: _play("wear"))
	p.consumer.used.connect(_play)
	p.called.connect(
		func(id: String, _reach_m: float) -> void: _sound(call_event(id), Audio.NOWHERE)
	)
	p.fire_use.striking.connect(
		func(igniter: String, at: Vector3) -> void: _sound(strike_event(igniter), at)
	)


## Listens to a node that came into the game: things, falling trees, buttons.
func meet(n: Node) -> void:
	if n is WorldItem:
		if _first(n):
			(n as WorldItem).impacted.connect(_on_impact.bind(n))
	elif n is FallingTree:
		if _first(n):
			_on_tree(n as FallingTree)
	elif n is BuildLeaf:
		if _first(n):
			(n as BuildLeaf).moved.connect(_on_leaf.bind(n))
	elif n is BuildSystem:
		if _first(n):
			(n as BuildSystem).placed.connect(_on_placed)
			(n as BuildSystem).fell.connect(_on_piece.bind("piece_fall"))
	elif n is TroughPanel:
		if _first(n):
			(n as TroughPanel).stirred.connect(_play.bind("stir"))
	elif n is BaseButton and _first(n):
		(n as BaseButton).pressed.connect(func() -> void: _play("button"))


## The event for a hit on a target of `tool_class`; "" for none.
func hit_event(tool_class: StringName, outcome: StringName) -> String:
	if outcome == ToolUse.WRONG:
		return str(_cfg.get("wrong", ""))
	return str((_cfg.get("hit", {}) as Dictionary).get(String(tool_class), ""))


## The event for an igniter that is used; "" for none.
func strike_event(igniter: String) -> String:
	return str((_cfg.get("strike", {}) as Dictionary).get(igniter, ""))


## The event for something that is blown to be heard; "" for none.
func call_event(id: String) -> String:
	return str((_cfg.get("call", {}) as Dictionary).get(id, ""))


## The event for something of `material` that lands.
func impact_event(material: String) -> String:
	var table: Dictionary = _cfg.get("impact", {})
	return str(table.get(material, table.get("", "")))


## A swing came to its hit (PlayerTools.landed).
func on_hit(touched: Dictionary, target: ToolTarget, outcome: StringName) -> void:
	if touched.is_empty():
		return
	var at: Vector3 = touched.get("point", Audio.NOWHERE)
	if target == null:
		_play("blunt_wood" if _is_timber(touched.get("collider")) else "blunt", at)
		return
	_sound(hit_event(target.tool_class, outcome), at)
	if outcome == ToolUse.BROKE:
		_play("broke", at)


static func _is_timber(body: Variant) -> bool:
	return body is Object and (body as Object).get_meta(Shelter.KIND_META, "") == "timber"


func on_shot(shot: Projectile) -> void:
	_play("shot")
	shot.ended.connect(
		func(at: Vector3, target: Node, _damage: float) -> void:
			_play("shot_flesh" if target is Animal else "shot_end", at)
	)


## The rush of air comes with the fast part of the swing, "swing_s" after it
## began, not with the drawing back.
func _on_swing(_stamina: float, tree: SceneTree) -> void:
	var wait := float(_cfg.get("swing_s", 0.0))
	tree.create_timer(wait, false).timeout.connect(func() -> void: _play("swing"))


func _on_impact(_j: float, _damage: float, sound: int, _target: Node, w: WorldItem) -> void:
	if IMPACT_DB.has(sound) and w.stack != null:
		_sound(impact_event(w.stack.def.material), w.global_position, IMPACT_DB[sound])


func _on_leaf(opens: bool, leaf: BuildLeaf) -> void:
	_play("door_open" if opens else "door_shut", leaf.middle())


## A piece that is poured sounds like that, others like work with a hammer.
func _on_placed(piece: Structure.Piece, place: Transform3D) -> void:
	_play("piece_pour" if BuildSystem.is_wet(piece) else "piece_put", place.origin)


func _on_piece(_piece: Structure.Piece, place: Transform3D, key: String) -> void:
	_play(key, place.origin)


## Cracks at the cut, a rush on the way down, the crash where the crown lands.
func _on_tree(tree: FallingTree) -> void:
	var foot := tree.global_position
	_play("tree_crack", foot)
	_play("tree_fall", foot + Vector3.UP * tree.length_m * 0.5)
	tree.hit_ground.connect(
		func(_id: int, at: Vector3) -> void: _play("tree_crash", (foot + at) * 0.5)
	)


func _on_message(key: String, _args: Dictionary) -> void:
	if key == "msg.gain":
		_play("take")


func _play(what: String, at := Audio.NOWHERE) -> void:
	_sound(str(_cfg.get(what, "")), at)


func _sound(id: String, at: Vector3, db := 0.0) -> void:
	if id != "":
		Audio.play(StringName(id), at, db)


func _first(n: Node) -> bool:
	if n.has_meta(HEARD):
		return false
	n.set_meta(HEARD, true)
	return true
