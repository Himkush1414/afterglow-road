class_name TorchFlame
extends Node3D
## The burning head of a lit torch: a small flame that stands upright however
## the torch is held and trails behind when it is moved, a light at the head
## and a few embers. Numbers: the "torch" entry of the "fire" tuning
## (flame_m, light_range_m, light_energy, embers; without them the look of
## its heat level) and the "fire_fx" group. light_up_m: the light sits this
## high over the head, so that it does not burn out the hand that holds it.

## Metres per second at which the flame trails as in a wind of that speed.
const DRAG := 1.0
## How fast the flame follows a change of movement (share per second).
const FOLLOW := 7.0
## The flame's foot lies this share of its height below the top of the head.
const SUNK := 0.3
## Its embers are this share of a campfire's: they fly past close by.
const EMBER_SIZE := 0.45

var flame := FireFlame.new()
var light := FireLight.new()
var embers: FireEmbers

var _last := Vector3.INF
var _way := Vector3.ZERO


## The flame for a torch, or null when numbers are missing. `phone`: the
## phone path.
static func create(torch: Dictionary, fx: Dictionary, phone: bool) -> TorchFlame:
	var t := TorchFlame.new()
	t.name = "TorchFlame"
	if not t._setup(torch, fx, phone):
		t.flame.free()
		t.light.free()
		t.free()
		return null
	return t


## A flame on `look` with the numbers `torch` of its kind (on its head, or at
## the share flame_at of its height), or null. It becomes a
## child of `under`, else of the look.
static func on(look: Node3D, torch: Dictionary, under: Node = null) -> TorchFlame:
	var phone := Quality.preset_id.begins_with("phone")
	var t := create(torch, ContentDB.tuning("fire_fx"), phone)
	if t != null:
		t.position = head_of(look, float(torch.get("flame_at", 1.0)))
		(look if under == null else under).add_child(t)
	return t


func _setup(torch: Dictionary, fx: Dictionary, phone: bool) -> bool:
	if not torch.has("level") or not flame.setup(fx, phone) or not light.setup(fx):
		return false
	var level := int(torch.level)
	light.show_level(level)
	light.omni_range = float(torch.get("light_range_m", light.omni_range))
	light.base_energy = float(torch.get("light_energy", light.base_energy))
	light.visible = light.base_energy > 0.0 and light.omni_range > 0.0
	var tall := float(torch.get("flame_m", flame.height_of(level)))
	flame.show_height(tall)
	for card in flame.cards:
		card.set_instance_shader_parameter("gain", float(torch.get("flame_gain", 1.0)))
		card.set_instance_shader_parameter("round_foot", 1.0)
	flame.position.y = -SUNK * tall
	light.position = Vector3(0.0, maxf(tall * 0.5, float(torch.get("light_up_m", 0.0))), 0.0)
	add_child(flame)
	add_child(light)
	var few := int(torch.get("embers", 0))
	if few > 0:
		var own := fx.duplicate()
		own.embers_by_level = [few]
		own.ember_radius_m = tall * 0.15
		own.ember_size_m = float(fx.ember_size_m) * EMBER_SIZE
		embers = FireEmbers.new()
		if embers.setup(own, phone):
			add_child(embers)
		else:
			embers.free()
			embers = null
	return true


## The middle of all that is drawn in `look`, in its own space, at the share
## `up` of its height (1: the top).
static func head_of(look: Node3D, up := 1.0) -> Vector3:
	var box := AABB()
	var any := false
	for n: Node in look.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m.mesh == null:
			continue
		var to_look := Transform3D.IDENTITY
		var at: Node = m
		while at != look:
			to_look = (at as Node3D).transform * to_look
			at = at.get_parent()
		var part := to_look * m.mesh.get_aabb()
		box = box.merge(part) if any else part
		any = true
	var mid := box.get_center()
	return Vector3(mid.x, lerpf(box.position.y, box.end.y, up), mid.z)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	global_basis = Basis.IDENTITY  # flames rise, however the torch is held
	var at := global_position
	if _last.is_finite():
		var now := ((at - _last) / delta).limit_length(12.0)
		_way = _way.lerp(now, minf(delta * FOLLOW, 1.0))
	_last = at
	flame.set_wind(-_way, _way.length() * DRAG)
