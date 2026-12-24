class_name WaterSounds
extends Node
## Water that is heard from its shore (19 §2.2): around the ear rings of
## points are asked for water, and the nearest of each kind gets one loop
## that moves along with it. Event names by kind of water and the radii: the
## "water" object of the "audio" tuning.

const KEYS: Array[String] = ["by_kind", "rings_m"]
const WAYS := 12
## So few points are asked in one frame that phones do not feel it.
const POINTS := 2
const FADE_S := 1.5
## The sound goes this share of the way to the nearest point per look.
const FOLLOW := 0.7

## Callable() -> Vector3: where one hears from.
var ear: Callable
## Callable(pos) -> StringName: the kind of water there, &"" when dry.
var kind_at: Callable

var _cfg := {}
## Kind -> {node, now, want, at}.
var _loops := {}
## Kind -> nearest point of the look that is running.
var _found := {}
## Kind -> [sum of points, count] of the ring that is running.
var _sums := {}
var _ring := 0
var _way := 0


func setup(cfg: Dictionary) -> bool:
	if not cfg.has_all(KEYS):
		return false
	_cfg = cfg
	for kind: String in cfg.by_kind:
		var at := Node3D.new()
		at.top_level = true
		add_child(at)
		var node := Audio.loop(StringName(cfg.by_kind[kind]), at, true)
		_loops[StringName(kind)] = {"at": at, "node": node, "now": 0.0, "want": 0.0}
	return true


func _process(delta: float) -> void:
	if _loops.is_empty() or not ear.is_valid():
		return
	var at: Vector3 = ear.call()
	for i in POINTS:
		_ask(at)
	for kind: StringName in _loops:
		var l: Dictionary = _loops[kind]
		l.now = move_toward(l.now, l.want, delta / FADE_S)
		Audio.level(l.node, l.now)


## Asks the next point. A kind is heard from the middle of its points on the
## nearest ring that has any: a shore from its middle, water on both sides
## from between. After the last ring the loops get their new places.
func _ask(at: Vector3) -> void:
	var rings: Array = _cfg.rings_m
	var way := Vector2.from_angle(TAU * _way / WAYS) * float(rings[_ring])
	var pos := at + Vector3(way.x, 0.0, way.y)
	var kind: StringName = kind_at.call(pos)
	if kind != &"" and not _found.has(kind):
		var sum: Array = _sums.get_or_add(kind, [Vector3.ZERO, 0])
		sum[0] += pos
		sum[1] += 1
	_way += 1
	if _way < WAYS:
		return
	_way = 0
	for k: StringName in _sums:
		_found[k] = _sums[k][0] / float(_sums[k][1])
	_sums = {}
	_ring += 1
	if _ring >= rings.size():
		_place()
		_found = {}
		_ring = 0


func _place() -> void:
	for kind: StringName in _loops:
		var l: Dictionary = _loops[kind]
		l.want = 1.0 if _found.has(kind) else 0.0
		if l.want > 0.0:
			var node := l.at as Node3D
			node.position = node.position.lerp(_found[kind], FOLLOW if l.now > 0.0 else 1.0)
