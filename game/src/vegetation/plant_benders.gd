class_name PlantBenders
extends Node
## Pushes grass and flowers aside where someone walks: round the player's
## feet, in a wake that closes a moment later, and round the nearest animals.

## GrassField takes four spheres: two for the player, two for animals.
const ANIMALS := 2
const FOOT_M := 0.75
const WAKE_M := 0.6
## The wake follows the player within about this time.
const WAKE_S := 0.45
const ANIMAL_M := 0.8
## Animals farther than this bend nothing one could see.
const ANIMAL_FAR_M := 30.0

var _fields: Array[GrassField] = []
var _player := Callable()
var _animals := Callable()
var _wake := Vector3.INF
var _last: Array[Vector4] = []


## `player` returns the feet of the player (engine), or INF without one;
## `animals` the positions of the animals.
static func create(fields: Array[GrassField], player: Callable, animals: Callable) -> PlantBenders:
	var node := PlantBenders.new()
	node.name = "PlantBenders"
	node._fields = fields
	node._player = player
	node._animals = animals
	return node


func _process(delta: float) -> void:
	update(delta)


func update(delta: float) -> void:
	var feet: Vector3 = _player.call()
	if not feet.is_finite():
		return
	if not _wake.is_finite() or _wake.distance_to(feet) > 5.0:
		_wake = feet
	_wake = feet + (_wake - feet) * exp(-delta / WAKE_S)
	var spheres: Array[Vector4] = [_sphere(feet, FOOT_M), _sphere(_wake, WAKE_M)]
	var near: Array[Vector3] = []
	for at: Vector3 in _animals.call():
		if at.distance_to(feet) < ANIMAL_FAR_M:
			near.append(at)
	near.sort_custom(
		func(a: Vector3, b: Vector3) -> bool:
			return a.distance_squared_to(feet) < b.distance_squared_to(feet)
	)
	for at: Vector3 in near.slice(0, ANIMALS):
		spheres.append(_sphere(at, ANIMAL_M))
	if spheres == _last:
		return
	_last = spheres
	for f in _fields:
		f.set_benders(spheres)


static func _sphere(at: Vector3, radius: float) -> Vector4:
	return Vector4(at.x, at.y, at.z, radius)
