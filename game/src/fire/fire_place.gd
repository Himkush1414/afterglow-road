class_name FirePlace
extends StaticBody3D
## A fire in the world (09 §2, §5): a body of radius place_radius_m that the
## player focuses at fire priority (12 §2), holding the FireSource with its
## grill and pots and the FireVisual bound to it. Each frame it advances the
## fire to clock_now's game minute with the weather at its position
## (weather_at: [wind direction, effective wind m/s, rain load 0..1]),
## counts the embers relight in real seconds and gives the weather to the
## look. Numbers: the "fire" and "fire_fx" tuning groups.

## Asked to be taken apart (only a fire the player built: can_pack).
signal packed
## The hands go to work at it (smithing at a hot furnace).
signal station_used

## Text key of the fire's name (the build piece's name).
@export var name_key := ""
## Dynamic id (03 §5); seeds the lighting rolls.
@export var uid := 0

## Whether the panel offers to take it apart.
var can_pack := false
var fire := FireSource.new()
var visual := FireVisual.new()
var interactable := Interactable.new()
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0
## [wind direction (Vector3), effective wind m/s, rain load on the fire].
var weather_at: Callable = func(_pos: Vector3) -> Array: return [Vector3.ZERO, 0.0, 0.0]
var errors: PackedStringArray = []


## Builds a fire of type `kind` from the "fire" tuning `cfg` and the
## "fire_fx" tuning `fx`, the recipes (for its grill and pots) and
## `item_of`; `phone` picks the phone look; `seed` varies it. False with
## `errors`.
func setup(
	cfg: Dictionary,
	kind: String,
	fx: Dictionary,
	recipes: Array,
	item_of: Callable,
	phone := false,
	seed := 0
) -> bool:
	errors.clear()
	if not cfg.has("place_radius_m"):
		errors.append("fire place: missing place_radius_m")
	if not (fire.setup(cfg, kind) and fire.setup_cooking(recipes, item_of)):
		errors.append_array(fire.errors)
	if not visual.setup(fx, phone, item_of, seed):
		errors.append("fire place: fire_fx tuning missing")
	if not errors.is_empty():
		return false
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = float(cfg.place_radius_m)
	cyl.height = cyl.radius
	shape.shape = cyl
	shape.position.y = cyl.height * 0.5
	add_child(shape)
	add_child(fire)
	add_child(visual)
	visual.bind(fire)
	interactable.name_key = name_key
	interactable.priority = Interactable.PRIORITY_FIRE
	add_child(interactable)
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for n: Node in [fire, visual, interactable]:
			if is_instance_valid(n) and n.get_parent() == null:
				n.free()  # parts of a setup that failed


func _process(delta: float) -> void:
	if fire.kind == "":
		return
	var now := float(clock_now.call())
	var w: Array = weather_at.call(global_position)
	if fire.enclosed:  # walls and a roof of its own
		w = [w[0], 0.0, 0.0]
	fire.advance_to(now, float(w[1]), float(w[2]))
	fire.tick_real(delta, now)
	visual.set_weather(w[0], float(w[1]), float(w[2]))
