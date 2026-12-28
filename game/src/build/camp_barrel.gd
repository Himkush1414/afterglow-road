class_name CampBarrel
extends StaticBody3D
## An open vessel that collects rain (12 §6): it fills while it rains, by the
## clock, so also while the player is away or asleep. A tap fills the held
## container with clean water, or drinks when nothing to fill is held.

## The hand is on it.
signal used
## Asked to be taken apart.
signal packed

## Litres in a game minute of the heaviest rain on a square metre.
const LITERS_PER_GMIN := 0.4
## The longest time worked out at once, in game minutes.
const LONGEST_GMIN := 4320.0
const LOOK_S := 1.0
const FULL_AT := 0.9
const WATER := Color(0.16, 0.24, 0.26)

var name_key := ""
var room_l := 30.0
var liters := 0.0
var size := Vector3.ONE
var clock_now: Callable = func() -> float: return 0.0
## How hard it rains (0..1) in game minute `t`.
var rain_at: Callable = func(_t: float) -> float: return 0.0
var interactable := Interactable.new()

var _since := -1.0
var _wait := 0.0
var _level := MeshInstance3D.new()


func _ready() -> void:
	interactable.name_key = name_key
	interactable.primary_key = "prompt.use"
	interactable.hold_key = "prompt.take_apart"
	add_child(interactable)
	var disc := CylinderMesh.new()
	disc.top_radius = size.x * 0.42
	disc.bottom_radius = disc.top_radius
	disc.height = 0.004
	_level.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = WATER
	mat.roughness = 0.06
	mat.metallic_specular = 0.6
	_level.material_override = mat
	add_child(_level)
	_show()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = LOOK_S
		look_in(clock_now.call())


## Collects the rain up to game minute `now`.
func look_in(now: float) -> void:
	if _since < 0.0 or now < _since:
		_since = now
	var t := maxf(_since, now - LONGEST_GMIN)
	while t < now and liters < room_l:
		var step := minf(1.0, now - t)
		liters += float(rain_at.call(t + step * 0.5)) * step * LITERS_PER_GMIN * size.x * size.z
		t += step
	liters = minf(liters, room_l)
	_since = now
	_show()


## Fills `s` with the clean water there is; false when nothing moved.
func fill(s: ItemStack) -> bool:
	var moved := minf(WaterRules.capacity(s) - s.liters, liters)
	if moved <= 0.0:
		return false
	s.clean = s.clean or s.liters <= 0.0
	s.liters += moved
	liters -= moved
	_show()
	return true


## Takes one drink out: the litres, 0 when it is empty.
func sip(most: float) -> float:
	var got := minf(most, liters)
	liters -= got
	_show()
	return got


func middle() -> Vector3:
	return global_position + global_basis.y * size.y


func gather() -> void:
	used.emit()


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()


func to_save() -> Dictionary:
	return {"liters": liters, "since": _since}


func load_save(d: Dictionary) -> void:
	liters = clampf(float(d.get("liters", 0.0)), 0.0, room_l)
	_since = float(d.get("since", -1.0))
	_show()


func _show() -> void:
	_level.visible = liters > 0.01
	_level.position.y = size.y * lerpf(0.12, FULL_AT, liters / maxf(room_l, 0.01))
