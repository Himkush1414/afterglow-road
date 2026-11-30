extends TestCase
## Worn garments on the body (11 §4, T-11-4 in generic form, Q-162): on
## every body, each clothing item with meshes shows them when worn, tinted
## by its colour variant, and hides the skin and the base outfit under them;
## taking it off restores them; every clothing item outside the head slot
## has meshes (the hat waits for its own mesh, KNOWN_GAPS G-02).

var _root: Node3D
var _player: Player


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func test_t_11_4_garments_cover_and_restore() -> void:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		return  # content without body scenes (the sample)
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	var look := Appearance.default_of(cust)
	if not check(_player.setup(look, cust), ", ".join(_player.errors)):
		return
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	var colours: Dictionary = cust.get("garment_colours", {})
	var outfit: Array = (cust.outfit as Array).map(func(g: Dictionary) -> String: return g.garment)
	var clothing := ContentDB.ids("items").filter(
		func(id: String) -> bool: return ContentDB.item(StringName(id)).category == &"clothing"
	)
	check(not clothing.is_empty(), "content has clothing")
	for body_id: String in cust.body_scenes:
		look.body = body_id
		_player.body.apply_appearance(look, cust)
		for id: String in clothing:
			_check_garment(ContentDB.item(StringName(id)), outfit, colours, body_id)


func _check_garment(d: ItemDef, outfit: Array, colours: Dictionary, body_id: String) -> void:
	var tag := "%s on %s" % [d.id, body_id]
	var parts := _meshes(String(d.id) + "_")
	var slot := Equipment.slot_of(d)
	if slot != &"head":
		check(not parts.is_empty(), "%s: has meshes" % tag)
	if parts.is_empty():
		return
	check(colours.has(String(d.id)), "%s: has colours" % tag)
	check(parts.all(func(m: MeshInstance3D) -> bool: return not m.visible), "%s: hidden" % tag)
	var before := _visibility()
	var s := ItemStack.of(d)
	s.variant = 1
	_player.equipment.equip(s)
	var want := Color.from_string(String(colours[String(d.id)][1]), Color.WHITE)
	for m in parts:
		var seg := String(m.name).substr(String(d.id).length() + 1)
		check(m.visible, "%s: %s shown" % [tag, m.name])
		check(not _shown("skin_" + seg), "%s: skin under %s hidden" % [tag, seg])
		for g: String in outfit:
			check(not _shown(g + "_" + seg), "%s: base %s on %s hidden" % [tag, g, seg])
		var mat: ShaderMaterial = _player.body._materials[_player.body._meshes.find(m)][0]
		check(mat.get_shader_parameter("albedo") == want, "%s: tinted by variant 1" % tag)
	_player.equipment.unequip(slot)
	check_eq(_visibility(), before, "%s: taking it off restores the body" % tag)


func _meshes(prefix: String) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for m in _player.body._meshes:
		if String(m.name).begins_with(prefix):
			out.append(m)
	return out


func _shown(mesh_name: String) -> bool:
	for m in _player.body._meshes:
		if String(m.name) == mesh_name:
			return m.visible
	return false


func _visibility() -> Dictionary:
	var out := {}
	for m in _player.body._meshes:
		out[String(m.name)] = m.visible
	return out
