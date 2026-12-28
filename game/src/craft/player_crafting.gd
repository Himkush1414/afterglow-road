class_name PlayerCrafting
extends RefCounted
## The local player's crafting: the content's recipes with the player's
## inventory, what the save knows, the bag's column, a line for each new
## recipe, and things made without room laid down at the feet.

## A piece to set up was chosen in the list.
signal place_wanted(recipe: RecipeDef)

var rules := Crafting.new()

var _player: Player
var _toasts: Toasts


## Starts afresh for `player`; `saved`: the player's saved crafting or null.
func attach(player: Player, bag: InventoryUi, toasts: Toasts, saved: Variant) -> void:
	_player = player
	_toasts = toasts
	rules = Crafting.new()
	var list: Array[RecipeDef] = []
	for id: String in ContentDB.ids("recipes"):
		list.append(ContentDB.recipe(StringName(id)))
	for p in Camp.known():
		list.append(RecipeDef.for_piece(p))
	if ExploreMode.on():
		list = every_item(list)
	rules.setup(list, player.inventory)
	if saved is Dictionary:
		var gone := rules.load_save(saved)
		if not gone.is_empty():
			Log.warn("crafting", "saved recipes not in the content: %s" % ", ".join(gone))
	rules.free = ExploreMode.on()
	rules.learned.connect(_on_learned)
	rules.site = SiteStock.new(player)
	bag.craft.clock_now = player.clock_now
	if not bag.craft.made.is_connected(_on_made):
		bag.craft.made.connect(_on_made)
	if not bag.craft.place_wanted.is_connected(place_wanted.emit):
		bag.craft.place_wanted.connect(place_wanted.emit)
	bag.follow_crafting(rules)


## `list` without what is no item, and with a recipe that takes nothing for
## every item that is only found (ExploreMode).
static func every_item(list: Array[RecipeDef]) -> Array[RecipeDef]:
	var made := {}
	var out: Array[RecipeDef] = []
	for r in list:
		if r.piece != &"" or ContentDB.item(r.output) != null:
			out.append(r)
			made[r.output] = true
	for id: String in ContentDB.ids("items"):
		if not made.has(StringName(id)):
			var r := RecipeDef.new()
			r.id = StringName("found_" + id)
			r.output = StringName(id)
			r.qty = 1
			r.station = &"hand"
			r.time = 0.3
			r.time_unit = &"s"
			out.append(r)
	return out


func to_save() -> Dictionary:
	return rules.to_save()


## Two ways to make one thing are learned together: that is one idea to tell.
func _on_learned(recipe: RecipeDef) -> void:
	var def := ContentDB.item(recipe.output)
	var key := recipe.piece_name if def == null else def.name_key
	if recipe.station == RecipeDef.BUILDING:
		key = "build.title"  # one idea, not one for every wall
	if key == "" or _toasts == null:
		return
	var text := tr("msg.new_idea").format({"item": tr(key)})
	if not _toasts.texts().has(text):
		_toasts.show_text(text)


func _on_made(_recipe: RecipeDef, left: Array[ItemStack]) -> void:
	var cfg := ContentDB.tuning("handling")
	if not HandlingRules.missing(cfg).is_empty():
		return
	for s in left:
		var w := WorldItem.new()
		w.setup(s)
		w.by_player = true
		w.dropped_gmin = _player.clock_now.call()
		var view := _player.cam.global_basis
		var start := HandlingRules.drop_start(_player.chest_position(), -view.z, cfg)
		_player.place_item.call(w, Transform3D(Basis(Vector3.UP, _player.cam.yaw), start[0]))
		w.linear_velocity = start[1]
