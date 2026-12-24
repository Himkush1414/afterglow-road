class_name FireSounds
extends Node
## Fires that are heard (19 §2.3): the nearest MOST lit ones crackle by their
## heat, one that catches flares up and a piece laid on it knocks. Event
## names: the "fire" object of the "audio" tuning.

const KEYS: Array[String] = ["by_heat", "catch", "add"]
const MOST := 3
const LOOK_S := 0.5
const FADE_S := 1.0

## Callable() -> Vector3: where one hears from.
var ear: Callable

var _cfg := {}
## FireSource -> {event: loop}.
var _loops := {}
## FireSource -> [lit, pieces laid].
var _seen := {}
var _look_s := 0.0


func setup(cfg: Dictionary) -> bool:
	_cfg = cfg if cfg.has_all(KEYS) and not (cfg.by_heat as Array).is_empty() else {}
	return not _cfg.is_empty()


## Listens to `n` when it is a fire; what it is now makes no sound of its own.
func meet(n: Node) -> void:
	var fire := n as FireSource
	if fire == null or _seen.has(fire):
		return
	_seen[fire] = [fire.is_lit(), _pieces(fire)]
	fire.changed.connect(_on_changed.bind(fire))
	fire.tree_exiting.connect(_forget.bind(fire))


func _process(delta: float) -> void:
	if _cfg.is_empty() or not ear.is_valid():
		return
	_look_s -= delta
	if _look_s <= 0.0:
		_look_s = LOOK_S
		_choose(ear.call())
	for fire: FireSource in _loops:
		for id: String in _loops[fire]:
			var l: Dictionary = _loops[fire][id]
			l.now = move_toward(l.now, l.want, delta / FADE_S)
			Audio.level(l.node, l.now)


## The loop of a fire of heat `level` (1 and up); "" for none.
func event_of(level: int) -> String:
	var ids: Array = _cfg.by_heat
	return "" if level <= 0 else str(ids[mini(level, ids.size()) - 1])


## The fires of `fires` that are heard at `at`: the nearest MOST lit ones.
static func heard(fires: Array, at: Vector3) -> Array:
	var lit := fires.filter(func(f: FireSource) -> bool: return f.is_lit())
	lit.sort_custom(
		func(a: FireSource, b: FireSource) -> bool:
			return (
				a.global_position.distance_squared_to(at)
				< b.global_position.distance_squared_to(at)
			)
	)
	return lit.slice(0, MOST)


func _choose(at: Vector3) -> void:
	var near := heard(_seen.keys(), at)
	for fire: FireSource in _seen:
		var id := event_of(fire.heat_level()) if fire in near else ""
		if id != "" and not (_loops.get(fire, {}) as Dictionary).has(id):
			var node := Audio.loop(StringName(id), fire, true)
			if node != null:
				var own: Dictionary = _loops.get_or_add(fire, {})
				own[id] = {"node": node, "now": 0.0, "want": 0.0}
		for other: String in _loops.get(fire, {}):
			_loops[fire][other].want = 1.0 if other == id else 0.0


func _on_changed(fire: FireSource) -> void:
	var before: Array = _seen[fire]
	var now := [fire.is_lit(), _pieces(fire)]
	_seen[fire] = now
	if _cfg.is_empty() or not fire.is_inside_tree():
		return
	if now[0] and not before[0]:
		Audio.play(StringName(_cfg.catch), fire.global_position)
	elif now[1] > before[1]:
		Audio.play(StringName(_cfg.add), fire.global_position)


func _forget(fire: FireSource) -> void:
	_seen.erase(fire)
	_loops.erase(fire)


static func _pieces(fire: FireSource) -> int:
	return fire.kindling.size() + fire.fuel.size() + int(not fire.tinder.is_empty())
