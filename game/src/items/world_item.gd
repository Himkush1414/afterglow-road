class_name WorldItem
extends RigidBody3D
## One item stack lying loose in the world (12 §3, §10): an interactable
## (item name, take; item focus priority) with mass from the
## stack's weight. It shows the item's world scene when the item has one and
## a plain stand-in box otherwise; a stack of more than one shows a pile of
## 2–5 copies. An item of a flammable material carries a Burnable over its
## collision box (09 §6); burned away, it leaves the world and any charcoal
## lies in its place. A lit torch keeps burning on the ground (09 §3.1): a
## GroundFlame of the torch's ground reach until its lit_until, with the
## torch light; at its end the torch is used up. Saved as in the region format (04 §3.3 `items`),
## positions in map coordinates (D-20).

## First hit after a throw: energy (J), damage (HP), sound class
## (HandlingRules.Sound) and what was hit.
signal impacted(energy_j: float, damage: float, sound: int, target: Node)

## Falling faster than this (m/s) this far under the ground, it went through:
## it is put back on top. Nothing falls so in a cave.
const LOST_MS := 6.0
const LOST_M := 2.0

## Stand-in box edge for items without a world scene, metres.
## All loose things in the world.
const GROUP := &"loose_items"
const STAND_IN_M := 0.12
const PILE_MIN := 2
const PILE_MAX := 5
## An item's other shapes are files beside its world scene: ..._1.glb,
## ..._2.glb and so on.
const FIRST_SHAPE := "_1.glb"

## first shape file -> the files of all shapes
static var _shapes := {}

var stack: ItemStack
var uid := 0
var dropped_gmin := 0.0
var by_player := false
var interactable := Interactable.new()
## Height of the ground (m) at an engine x, z: Callable(x, z).
var ground_at := Callable()
## Present when the item's material can burn; it covers the collision box.
var burnable: Burnable
## Present while the item is a lit torch on the ground.
var flame: GroundFlame

var _shape := CollisionShape3D.new()
var _thrown := false
var _speed := 0.0
var _handling := {}


## Builds the body for `item_stack` (uid from Ids when 0).
func setup(item_stack: ItemStack, item_uid := 0) -> void:
	add_to_group(GROUP)
	stack = item_stack
	uid = item_uid if item_uid != 0 else Ids.next()
	mass = maxf(0.01, stack.weight_kg())
	interactable.name_key = stack.def.name_key
	interactable.primary_key = "prompt.take"
	interactable.priority = Interactable.PRIORITY_ITEM
	add_child(interactable)
	_build_visual()
	_attach_burnable()
	_attach_flame()


## Sends the item flying at `velocity`; its first contact is an impact
## (07 §3.3) with numbers from `handling` (the "handling" tuning group).
func throw(velocity: Vector3, handling: Dictionary) -> void:
	_handling = handling
	linear_velocity = velocity
	_speed = velocity.length()
	_thrown = true
	contact_monitor = true
	max_contacts_reported = 1
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func _physics_process(_delta: float) -> void:
	if _thrown:
		_speed = linear_velocity.length()  # speed just before a contact
	if linear_velocity.y < -LOST_MS and ground_at.is_valid():
		_come_back()


## Puts it back on the ground when it fell through: far from the player the
## ground has no solid shape, and a hard landing may miss it.
func _come_back() -> void:
	var top := float(ground_at.call(global_position.x, global_position.z))
	if global_position.y > top - LOST_M:
		return
	global_position.y = top + (_shape.shape as BoxShape3D).size.y * 0.5
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()
	sleeping = true


func _on_body_entered(target: Node) -> void:
	if not _thrown:
		return
	_thrown = false
	set_deferred(&"contact_monitor", false)  # not allowed inside the contact callback
	var energy := HandlingRules.impact_energy(mass, _speed)
	var damage := HandlingRules.impact_damage(energy, _handling)
	if target.has_method(&"take_impact"):
		target.call(&"take_impact", damage, self)
	impacted.emit(energy, damage, HandlingRules.impact_sound(energy, _handling), target)


## Rebuilds the copies, collision and mass after the stack changed.
func refresh() -> void:
	for c in get_children():
		if c != interactable and c != burnable and c != flame:
			remove_child(c)
			c.queue_free()
	_shape = CollisionShape3D.new()
	mass = maxf(0.01, stack.weight_kg())
	_build_visual()
	if burnable != null:
		burnable.mass_kg = stack.weight_kg()
		_fit_burnable()


## Copies shown for the stack: 1, or 2–5 for a pile.
func copies() -> int:
	return 1 if stack.n <= 1 else clampi(stack.n, PILE_MIN, PILE_MAX)


func _build_visual() -> void:
	var box := AABB()
	for i in copies():
		var copy := visual_of(stack.def, uid + i)
		# a pile: copies side by side, every other one on top
		copy.position = Vector3((i % 2) * STAND_IN_M, (i / 2) * STAND_IN_M * 0.5, 0.0)
		add_child(copy)
		box = box.merge(bounds_of(copy)) if i > 0 else bounds_of(copy)
	var shape := BoxShape3D.new()
	shape.size = box.size.max(Vector3.ONE * 0.02)
	_shape.shape = shape
	_shape.position = box.get_center()
	add_child(_shape)


## A Burnable for a flammable material, with the stack's weight and uid.
func _attach_burnable() -> void:
	var mat := ContentDB.material(stack.def.material)
	if mat == null or not mat.flammable:
		return
	var b := Burnable.new()
	if not b.setup(mat, stack.weight_kg(), ContentDB.tuning("fire")):
		Log.warn("items", "; ".join(b.errors))
		b.free()
		return
	b.name = "Burnable"
	b.uid = uid
	b.burnt.connect(_on_burnt)
	burnable = b
	add_child(b)
	_fit_burnable()


## It was lit while it lay here: it burns from now on.
func show_flame() -> void:
	if flame == null:
		_attach_flame()


## A lit torch (the fire tuning's torch item with a lit_until) burns on
## the ground until its lit_until: a GroundFlame with the torch's ground
## reach and the look of a burning torch; then it is used up.
func _attach_flame() -> void:
	var cfg := TorchRules.numbers_of(
		ContentDB.tuning("fire").get("torch", {}), str(stack.def.id) if stack.def != null else ""
	)
	if stack.lit_until < 0.0 or cfg.is_empty():
		return
	var g := GroundFlame.new()
	g.name = "GroundFlame"
	g.reach_m = float(cfg.get("ground_reach_m", 0.0))
	g.ends_gmin = stack.lit_until
	g.out.connect(_leave_world if str(cfg.get("fuel_item", "")) == "" else _lamp_empty)
	flame = g
	add_child(g)
	TorchFlame.on(self, cfg, g)


## A lamp burned all its fuel: it stays, unlit and empty.
func _lamp_empty() -> void:
	stack.lit_until = -1.0
	stack.dur = 0
	flame.queue_free()
	flame = null


## Leaves the world at once (out of its groups and saves now) and is freed.
func _leave_world() -> void:
	if get_parent() != null:
		get_parent().remove_child(self)
	queue_free()


## Burned away: leaves the world at once (so it is not saved again) with
## `charcoal` pieces of the fire tuning's charcoal item in its place.
func _on_burnt(charcoal: int) -> void:
	var parent := get_parent()
	if charcoal > 0 and parent != null:
		var id := StringName(str(ContentDB.tuning("fire").get("charcoal_item", "")))
		var coal_def := ContentDB.item(id)
		if coal_def == null:
			Log.warn("items", "no charcoal item '%s'" % id)
		else:
			var coal := WorldItem.new()
			coal.setup(ItemStack.of(coal_def, charcoal, burnable.ends_gmin))
			coal.by_player = by_player
			coal.dropped_gmin = burnable.ends_gmin
			coal.transform = transform
			parent.add_child(coal)
	_leave_world()


func _fit_burnable() -> void:
	burnable.size = (_shape.shape as BoxShape3D).size
	burnable.position = _shape.position


## The look of one unit of `item`: its world scene (of an item with several
## shapes the one for `pick`), or a stand-in box.
static func visual_of(item: ItemDef, pick := 0) -> Node3D:
	var path := item.world_scene
	if path == "" or not ResourceLoader.exists(path):
		return stand_in()
	var scene := load(shape_for(path, pick)) as PackedScene
	return ItemLook.apply(scene.instantiate() as Node3D)


## The file `pick` (any number) chooses among the shapes of `first`.
static func shape_for(first: String, pick: int) -> String:
	if not first.ends_with(FIRST_SHAPE):
		return first
	var all := shapes_of(first)
	return all[posmod(pick, all.size())]


## The files of all shapes of the item whose first is `first`.
static func shapes_of(first: String) -> PackedStringArray:
	if not _shapes.has(first):
		var all := PackedStringArray([first])
		var stem := first.trim_suffix(FIRST_SHAPE)
		while ResourceLoader.exists("%s_%d.glb" % [stem, all.size() + 1]):
			all.append("%s_%d.glb" % [stem, all.size() + 1])
		_shapes[first] = all
	return _shapes[first]


## A plain box for items without a world scene.
static func stand_in() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * STAND_IN_M
	mi.mesh = mesh
	return mi


## Bounds of the meshes of `copy` in this body's space.
static func bounds_of(copy: Node3D) -> AABB:
	var out := AABB(copy.position, Vector3.ZERO)
	var first := true
	var meshes: Array = copy.find_children("*", "MeshInstance3D", true, false)
	if copy is MeshInstance3D:
		meshes.push_front(copy)
	for m: MeshInstance3D in meshes:
		if m.mesh == null:
			continue
		var xf := copy.transform
		var n: Node3D = m
		var rel := Transform3D.IDENTITY
		while n != copy:
			rel = n.transform * rel
			n = n.get_parent() as Node3D
		var box := (xf * rel) * m.mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


## The region save entry; `to_map` turns an engine position into a map one.
func to_save(to_map: Callable) -> Dictionary:
	var xf := global_transform
	xf.origin = to_map.call(xf.origin)
	return {
		"uid": uid,
		"stack": stack.to_save(),
		"xform": xf,
		"dropped_gmin": dropped_gmin,
		"by_player": by_player,
	}


## A new WorldItem from a region save entry (not yet in the tree; place it
## with `transform_of`), or null for an unknown item.
static func from_save(d: Dictionary, lookup: Callable) -> WorldItem:
	var s := ItemStack.from_save(d.get("stack", {}), lookup)
	if s == null:
		return null
	var w := WorldItem.new()
	w.setup(s, int(d.get("uid", 0)))
	w.dropped_gmin = float(d.get("dropped_gmin", 0.0))
	w.by_player = bool(d.get("by_player", false))
	return w


## The engine transform of a save entry; `to_node` turns a map position
## into an engine one.
static func transform_of(d: Dictionary, to_node: Callable) -> Transform3D:
	var xf: Transform3D = d.get("xform", Transform3D.IDENTITY)
	xf.origin = to_node.call(xf.origin)
	return xf
