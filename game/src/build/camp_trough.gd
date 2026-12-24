class_name CampTrough
extends CampStation
## A mixing trough that stands in the world (15 §4.5): shows how full it is
## and whether the mix is still wet. What has set hard is something a hammer
## can strike; the last hit it needs leaves the trough empty.

## Real seconds between looks at the clock.
const LOOK_S := 1.0
const HAMMER := &"hammer"
const WET_COLOUR := Color(0.2, 0.195, 0.183)
const HARD_COLOUR := Color(0.36, 0.352, 0.33)
## The mix at the bottom and at the brim, as a share of the trough's size.
const LOW := Vector3(0.82, 0.32, 0.6)
const HIGH := Vector3(0.88, 0.86, 0.84)

var mix := TroughMix.new()
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0
## The hard rest as something to strike; null while there is none.
var target: ToolTarget

var _size := Vector3.ONE
var _surface := MeshInstance3D.new()
var _material := StandardMaterial3D.new()
var _look_s := 0.0


## `size`: of the whole trough in metres.
func setup(size: Vector3) -> void:
	_size = size
	height_m = size.y
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	_surface.mesh = plane
	var noise := NoiseTexture2D.new()
	noise.width = 128
	noise.height = 128
	noise.seamless = true
	noise.as_normal_map = true
	noise.bump_strength = 3.0
	noise.noise = FastNoiseLite.new()
	(noise.noise as FastNoiseLite).frequency = 0.03
	_material.normal_enabled = true
	_material.normal_texture = noise
	_surface.material_override = _material
	add_child(_surface)
	refresh()


func _process(delta: float) -> void:
	_look_s -= delta
	if _look_s <= 0.0:
		_look_s = LOOK_S
		refresh()


## Shows the trough as it is now.
func refresh() -> void:
	mix.advance(clock_now.call())
	_surface.visible = mix.units > 0
	var share := LOW.lerp(HIGH, mix.fill_share()) if mix.units > 0 else LOW
	_surface.position.y = _size.y * share.y
	_surface.scale = Vector3(_size.x * share.x, 1.0, _size.z * share.z)
	_material.albedo_color = HARD_COLOUR if mix.hardened else WET_COLOUR
	_material.roughness = 0.95 if mix.hardened else 0.35
	if mix.hardened and target == null:
		target = ToolTarget.new()
		target.tool_class = HAMMER
		target.about = func() -> Dictionary: return {"name_key": name_key, "left": mix.hard_share()}
		target.struck.connect(_on_struck)
		add_child(target)
	elif not mix.hardened and target != null:
		target.queue_free()
		target = null


func _on_struck(_power: float, _from: Vector3) -> void:
	mix.hit()
	refresh()


## The materials that lie in it: [{"item", "qty"}].
func contents() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: StringName in mix.stores:
		out.append({"item": String(id), "qty": mix.stores[id]})
	return out
