class_name Camp
extends Node3D
## What the player set up in the open (16 §2, free pieces): fires, a tent, a
## bedroll, boxes, a block to chop on, a trough to mix in, a furnace and a
## kiln. A piece is chosen in the crafting list, or placed from the hand (a
## snare), shown as a ghost and paid for when it is put down; packing it up
## gives back what was paid. All of it is saved, by place in the world and
## height over the ground.

const SECTION := "camp"
## What pieces that can be set up do ("use" in the content).
const FIRE := &"fire"
const BED := &"bed"
const BOX := &"box"
const STATION := &"station"
const TROUGH := &"trough"
const SNARE := &"snare"
const RACK := &"rack"
const BARREL := &"barrel"
const LAMP := &"lamp"
const BLOCK := &"block"
const PLAIN := &"plain"
## Layers: 2 world (stops walkers), 3 player pieces (keeps rain off), 9 wind.
const SOLID := 1 << 1
const PIECE := 1 << 2
const WIND := 1 << 8
const BOX_SLOTS := 24
## How well a tent keeps weather out (16 §6).
const TENT_ENCLOSURE := 0.9
## How far from a work place its things can still be made.
const WORK_M := 5.0
const REACH_M := 4.5
const BUILD_REACH_M := 6.0
const BED_SLOPE_DEG := 15.0
const SLOPE_DEG := 20.0
const CANVAS_M := 0.03
## The share of its cost a piece leaves when it falls.
const RUINS := 0.5
## What stands higher over the ground than this leaves the plants alone (m).
const PLANTS_M := 1.0
## Real seconds between looks at the snares.
const SNARE_LOOK_S := 1.0

## uid -> {"id", "node", "paid": [{"item", "qty"}]}.
var pieces := {}
## What the player builds piece by piece (null outside a game).
var buildings: BuildSystem

var _builder := Builder.new()
var _work: BuildWork
var _smoke := SmokyRooms.new()
var _blocks := BlockSnap.new()

var _game: Game
var _look_s := 0.0
## While a save is set up the plants wait for the last piece.
var _loading := false
var _trough_panel: TroughPanel
## The trough the panel is open on.
var _open_trough: CampTrough
## What protects a place: tents here, else roofs and walls.
var _shelter := Shelter.new()


## Adds the camp to `game` and follows its crafting list.
static func add_to(game: Game) -> Camp:
	var c := Camp.new()
	c.name = "Camp"
	c._game = game
	game.add_child(c)
	c._add_buildings()
	game.crafting.place_wanted.connect(c.begin)
	c._shelter.setup(ContentDB.tuning("shelter"), game.get_world_3d())
	c._shelter.inside_of = c._tent_at
	SaveGame.register_section(SECTION, c.to_save, c.load_save)
	return c


## What `player` asks the camp for.
func serve(player: Player) -> void:
	player.place_piece = begin_held
	player.shelter_at = shelter_at
	player.work_on_building = _work.press
	player.interactor.hold_else = _work.hold_intent


## [kind, enclosure 0..1] of the shelter at `pos` (Player.shelter_at).
func shelter_at(pos: Vector3) -> Array:
	return _shelter.at(pos)


## The tent around `pos` as shelter_at gives it; [] outside of tents.
func _tent_at(pos: Vector3) -> Array:
	for uid: int in pieces:
		var bed := pieces[uid].node as CampBed
		if bed != null and bed.covers(pos):
			return [bed.kind, bed.enclosure]
	return []


func _add_buildings() -> void:
	buildings = BuildSystem.new()
	buildings.name = "Buildings"
	buildings.setup(_game.world)
	buildings.clock_now = func() -> float: return _game.clock.now_gmin
	add_child(buildings)
	_builder.setup(_game, buildings)
	_work = BuildWork.new()
	_work.setup(_game, buildings)
	add_child(_work)
	_smoke.name = "SmokyRooms"
	_smoke.setup(ContentDB.tuning("fire"), buildings, _shelter.look)
	add_child(_smoke)
	_work.taken.connect(_give_back)
	buildings.changed.connect(func(_s: Structure) -> void: _clear_ground())
	buildings.fell.connect(_leave_ruins)
	SaveGame.register_section(BuildSystem.SECTION, buildings.to_save, buildings.load_save)


## All that was paid for a piece one takes down comes back (16 §2.6).
func _give_back(piece: Structure.Piece, place: Transform3D) -> void:
	var back := _stacks_of(piece.paid, 1.0)
	GameSpots.hand_over(_game, back, place.translated_local(Vector3.UP * 0.5).origin)


## `share` of what `paid` lists, as things.
func _stacks_of(paid: Array, share: float) -> Array[ItemStack]:
	var out: Array[ItemStack] = []
	var mixed := _recipe_at(&"mixing_trough")
	var rubble: Dictionary = ContentDB.tuning("trough").get("rubble", {})
	for o in left_of(paid, share, mixed.output if mixed != null else &"", rubble):
		var def := ContentDB.item(o.item)
		if def != null:
			out.append(ItemStack.of(def, int(o.qty), _game.clock.now_gmin))
	return out


## What is left of `paid`: `share` of it, but of what was mixed (`mixed`) only
## `rubble` ({"item", "share"}), however the piece came down.
static func left_of(
	paid: Array, share: float, mixed: StringName, rubble: Dictionary
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for o: Dictionary in paid:
		var id := StringName(str(o.item))
		var part := share
		if id == mixed and not rubble.is_empty():
			id = StringName(str(rubble.item))
			part = float(rubble.share)
		var n := int(float(o.qty) * part)
		if n > 0:
			out.append({"item": id, "qty": n})
	return out


## Half of what a fallen piece cost lies where it was (16 §4).
func _leave_ruins(piece: Structure.Piece, place: Transform3D) -> void:
	for s in _stacks_of(piece.paid, RUINS):
		var w := WorldItem.new()
		w.setup(s)
		_game.player.place_item.call(w, place.translated_local(Vector3.UP * 0.5))


func _exit_tree() -> void:
	SaveGame.unregister_section(SECTION)
	SaveGame.unregister_section(BuildSystem.SECTION)


## The pieces of the content that can be set up here.
static func known() -> Array[PieceDef]:
	var out: Array[PieceDef] = []
	for id: String in ContentDB.ids("pieces"):
		var p := ContentDB.piece(StringName(id))
		if p.use != &"" and p.use != SNARE:
			out.append(p)
	for id: String in ContentDB.ids("pieces"):
		var p := ContentDB.piece(StringName(id))
		if Structure.PLACES.has(p.slot) and p.scene != "":
			out.append(p)
	return out


## Shows the ghost of piece `id` that the held item stands for; false when it
## is none that can be set up.
func begin_held(id: StringName) -> bool:
	var piece := ContentDB.piece(id)
	if piece == null or piece.use == &"":
		return false
	if piece.use == SNARE:
		var cfg := ContentDB.tuning("snares")
		if cfg.is_empty():
			return false
		if snares().size() >= int(cfg.most):
			_game.player.message.emit("msg.snares_most", {"n": int(cfg.most)})
			return true
	begin(RecipeDef.for_piece(piece))
	return true


func snares() -> Array[Snare]:
	var out: Array[Snare] = []
	for uid: int in pieces:
		if pieces[uid].node is Snare:
			out.append(pieces[uid].node)
	return out


## Lets the player feel the smoke of an open fire in a closed room.
func _feel_smoke(delta: float) -> void:
	var p := _game.player
	if p == null or not _smoke.advance(delta, p.motor.global_position):
		return
	if _game.screen_fx != null:
		_game.screen_fx.haze_to = _smoke.thickness
	if _smoke.thickness < 1.0:
		return
	var now := _game.clock.now_gmin
	if not p.effects.is_active(SmokyRooms.EFFECT, now):
		p.message.emit("hint.smoke", {})
	p.effects.start(SmokyRooms.EFFECT, now, p.vitals.gmin_real_s)


func _process(delta: float) -> void:
	_feel_smoke(delta)
	_look_s -= delta
	if _look_s > 0.0:
		return
	_look_s = SNARE_LOOK_S
	var all := snares()
	if all.is_empty():
		return
	var chance := float(ContentDB.tuning("gathering").snare_chance)
	var cfg := ContentDB.tuning("snares")
	for s in all:
		var mult := near_mult(s, all, float(cfg.near_m), float(cfg.near_mult))
		s.look_in(_game.clock.now_gmin, float(_trap(s.piece).get("chance", chance)) * mult)


## `mult` when another one of `all` is within `near_m` of `s`, else 1.
static func near_mult(s: Snare, all: Array[Snare], near_m: float, mult: float) -> float:
	for other in all:
		if other != s and other.global_position.distance_to(s.global_position) < near_m:
			return mult
	return 1.0


## Shows the ghost of the piece `recipe` stands for; putting it down pays.
func begin(recipe: RecipeDef) -> void:
	var piece := ContentDB.piece(recipe.piece)
	var player := _game.player
	if piece == null or player == null:
		return
	_game.book.close()
	player.cancel_placement()
	if Structure.PLACES.has(piece.slot):
		_begin_building(recipe, piece)
		return
	if piece.use == BLOCK:
		_begin_block(recipe, piece)
		return
	var bed: bool = piece.use == BED
	var wet := piece.use == SNARE and _trap(piece.id).has("water_m")
	player.placement.water = null if wet else player.motor.water
	player.placement.start_free(
		look_of(piece),
		{
			"size": piece.size_m,
			"slope_deg": BED_SLOPE_DEG if bed else SLOPE_DEG,
			"upright": piece.upright,
			"reach_m": REACH_M,
			"step_deg": float(ContentDB.tuning("handling").get("place_step_deg", 15.0)),
			"refuses": _no_trap_here.bind(piece),
		},
		func(at: Transform3D) -> void: _pay_at(at, _pay_and_put.bind(recipe, piece, at))
	)
	player.interactor.blocked = true
	InputRouter.placing = true


## Like begin, for a piece that takes its place in a building; the next one
## follows until there is nothing left to pay with or the player stops.
func _begin_building(recipe: RecipeDef, piece: PieceDef, turns := 0) -> void:
	var player := _game.player
	player.placement.start_snapped(
		look_of(piece),
		BUILD_REACH_M,
		_builder.place_for.bind(piece),
		func(at: Transform3D) -> void: _pay_at(at, _pay_and_build.bind(recipe, piece))
	)
	player.placement.turns = turns
	# a piece that stands on the ground needs no other, only a nearer spot
	if piece.support_base > 0.0:
		player.placement.nowhere = BuildSnap.REACH
	player.interactor.blocked = true
	InputRouter.placing = true


## Like begin, for a block: the next one follows while there is something to
## pay with.
func _begin_block(recipe: RecipeDef, piece: PieceDef, turns := 0) -> void:
	var player := _game.player
	_blocks.space = _game.get_world_3d().direct_space_state
	_blocks.height_at = _game.world.height_at
	_blocks.depth_at = _game.water.depth_at
	_blocks.exclude = player.placement.exclude
	player.placement.start_snapped(
		look_of(piece),
		REACH_M,
		_blocks.find.bind(piece),
		func(at: Transform3D) -> void: _pay_at(at, _pay_and_stack.bind(recipe, piece, at))
	)
	player.placement.turns = turns
	player.placement.nowhere = "ghost.reach"
	player.interactor.blocked = true
	InputRouter.placing = true


func _pay_and_stack(recipe: RecipeDef, piece: PieceDef, at: Transform3D) -> void:
	var turns := _game.player.placement.last_turns
	_pay_and_put(recipe, piece, at)
	if _game.crafting.rules.can_make(recipe):
		_begin_block(recipe, piece, turns)


## Calls `pay` with what lies ready around `at`, not around the player.
func _pay_at(at: Transform3D, pay: Callable) -> void:
	var site := _game.crafting.rules.site
	site.at = at.origin
	pay.call()
	site.at = Vector3.INF


func _pay_and_build(recipe: RecipeDef, piece: PieceDef) -> void:
	var rules := _game.crafting.rules
	if not rules.can_make(recipe):
		_game.player.message.emit("msg.missing_parts", {})
		return
	var spot := _builder.spot
	if spot == null or buildings.put(spot, piece, rules.plan(recipe)[0]) == null:
		return  # refused: nothing is paid
	rules.make(recipe, ContentDB.item, _game.clock.now_gmin)
	if rules.can_make(recipe):
		_begin_building(recipe, piece, _builder.turns)


func _pay_and_put(recipe: RecipeDef, piece: PieceDef, at: Transform3D) -> void:
	if piece.use == SNARE:
		_put_snare(piece, at)
		return
	var rules := _game.crafting.rules
	var paid: Array = rules.plan(recipe)[0]
	if rules.make(recipe, ContentDB.item, _game.clock.now_gmin) == null:
		_game.player.message.emit("msg.missing_parts", {})
		return
	var node := put(piece.id, at, paid)
	if node is FirePlace:  # the wood it cost is laid ready to light
		for o: Dictionary in paid:
			for i in int(o.qty):
				(node as FirePlace).fire.add(ContentDB.item(StringName(str(o.item))))


## Sets up piece `id` at `at`; `paid` comes back when it is packed up. `uid`
## and `extra` are those of a saved one. The node, or null.
func put(id: StringName, at: Transform3D, paid: Array, uid := 0, extra: Variant = null) -> Node3D:
	var piece := ContentDB.piece(id)
	if piece == null or piece.use == &"":
		return null
	if uid == 0:
		uid = Ids.next()
	var node: Node3D = null
	match piece.use:
		FIRE:
			node = _fire(piece, at, extra)
		BED:
			node = _bed(piece, uid)
		BOX:
			node = _box(piece, uid, extra)
		STATION:
			node = _station(piece)
		TROUGH:
			node = _trough(piece, extra)
		SNARE:
			node = _snare(piece, uid, extra)
		RACK:
			node = _rack(piece, extra)
		BARREL:
			node = _barrel(piece, extra)
		LAMP:
			node = CampLamp.of(piece, _game, extra)
		BLOCK:
			node = CampBlock.of(piece, look_of(piece))
		PLAIN:
			node = _solid(CampStation.new(), piece)
	if node == null:
		return null
	node.connect(&"packed", pack.bind(uid))
	if node.get_parent() == null:
		add_child(node)
		node.global_transform = at
	pieces[uid] = {"id": id, "node": node, "paid": paid.duplicate(true)}
	if piece.upright:
		var footing := Footing.build(piece.size_m, at, _game.world.height_at)
		if footing != null:
			node.add_child(footing)
	_clear_ground()
	return node


## Keeps plants from growing through what stands here.
func _clear_ground() -> void:
	if _loading:
		return
	var holes := PackedVector3Array()
	for uid: int in pieces:
		var node: Node3D = pieces[uid].node
		var foot := node.global_position
		if foot.y - _game.world.height_at(foot.x, foot.z) > PLANTS_M:
			continue
		var id: StringName = pieces[uid].id
		var size := ContentDB.piece(id).size_m
		if ContentDB.piece(id).use == BED:  # its model lies along Z
			size = Vector3(size.z, size.y, size.x)
		holes.append_array(holes_of(size, node.global_transform))
	if buildings != null:
		holes.append_array(buildings.holes())
	for f: Node in _game.get_children():
		if f is GrassField:
			(f as GrassField).set_holes(holes)


## Circles (x, z, radius) in a row that cover a piece of `size` at `at`.
static func holes_of(size: Vector3, at: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var wide := minf(size.x, size.z)
	var length := maxf(size.x, size.z)
	var n := maxi(1, roundi(length / (wide * 0.5)))
	var step := length / n
	var radius := Vector2(wide * 0.5, step * 0.5).length()
	var along := at.basis.x if size.x > size.z else at.basis.z
	for i in n:
		var c := at.origin + along * (step * (i + 0.5) - length * 0.5)
		out.append(Vector3(c.x, c.z, radius))
	return out


func _fire(piece: PieceDef, at: Transform3D, saved: Variant) -> Node3D:
	var place := _game.add_fire(String(piece.id), at)
	if place == null:
		return null
	place.can_pack = true
	place.visual.rise_upright()
	place.station_used.connect(_open_station.bind(piece.id))
	var flue := Flue.scene_of(piece)
	if flue != "":
		_add_flue(place, piece, flue)
	elif piece.size_m.y > 1.0:  # more than a ring of stones to step over
		place.add_child(_block(piece.size_m))
	if piece.scene != "":
		place.add_child(look_of(piece))
	if saved is Dictionary:
		place.fire.load_save(saved, ContentDB.item)
	return place


## Gives the fireplace its shapes and a flue that leaves through the roof.
func _add_flue(place: FirePlace, piece: PieceDef, model: String) -> void:
	for shape in Flue.shapes(piece.size_m):
		place.add_child(shape)
	var look := ItemLook.apply((load(model) as PackedScene).instantiate() as Node3D)
	var flue := Flue.new()
	flue.setup(piece.size_m.y, ItemLook.meshes(look)[0], place.visual.smoke)
	look.free()
	place.add_child(flue)
	place.vented = true
	if buildings != null:
		buildings.changed.connect(flue.look_up.unbind(1))  # ends with the flue


func _bed(piece: PieceDef, uid: int) -> CampBed:
	var b := CampBed.new()
	b.kind = String(piece.id)
	b.name_key = piece.name_key
	b.uid = uid
	b.collision_mask = 0
	b.add_child(look_of(piece))
	if piece.size_m.y > 1.0:
		b.enclosure = TENT_ENCLOSURE
		b.room = Vector3(piece.size_m.z, piece.size_m.y, piece.size_m.x)
		b.collision_layer = PIECE | WIND
		for s in canvas_shapes(Vector3(piece.size_m.z, piece.size_m.y, piece.size_m.x)):
			b.add_child(s)
	else:
		b.collision_layer = 1 << (ResourceSpot.SOFT_LAYER - 1)
		b.add_child(_block(Vector3(piece.size_m.z, 0.16, piece.size_m.x)))
	return b


func _box(piece: PieceDef, uid: int, saved: Variant) -> CampBox:
	var b := CampBox.new()
	b.add_to_group(SiteStock.BOXES)
	b.sid = uid
	b.capacity = piece.holds if piece.holds > 0 else BOX_SLOTS
	b.name_key = piece.name_key
	b.collision_layer = SOLID
	b.collision_mask = 0
	b.add_child(look_of(piece))
	b.add_child(_block(piece.size_m))
	var c := b.item_container()
	c.opened = true  # nothing to roll
	if saved is Array:
		c.load_save(saved, ContentDB.item)
	return b


## Puts down a snare from the bag; it is a thing of its own, not a recipe.
func _put_snare(piece: PieceDef, at: Transform3D) -> void:
	var player := _game.player
	var why := _no_trap_here(at.origin, piece)
	if why != "":
		player.message.emit(why, {})
		return
	var cost: Dictionary = piece.cost[0][0]
	if player.inventory.take_out(StringName(str(cost.item)), int(cost.qty)) < int(cost.qty):
		player.message.emit("msg.missing_parts", {})
		return
	put(piece.id, at, [cost])


## Why `piece` catches nothing at `at`, or "" (also for what is no trap).
func _no_trap_here(at: Vector3, piece: PieceDef) -> String:
	if piece.use != SNARE:
		return ""
	var water: Array = _trap(piece.id).get("water_m", [])
	if water.size() != 2:
		return "" if _is_run(at) else "msg.snare_ground"
	var depth: float = _game.water.depth_at(at)
	var fits := depth >= float(water[0]) and depth <= float(water[1])
	return "" if fits else "msg.trap_water"


## The numbers of trap `id`: the common ones with its own over them.
static func _trap(id: StringName) -> Dictionary:
	var all := ContentDB.tuning("snares")
	var out := all.duplicate()
	out.merge((all.get("kinds", {}) as Dictionary).get(String(id), {}), true)
	return out


## Whether small animals run over the ground at `at`.
func _is_run(at: Vector3) -> bool:
	if _game.grass_field == null:
		return true
	var layer := String(_game.grass_field.main_layer(at))
	return layer in (ContentDB.tuning("snares").layers as Array)


func _snare(piece: PieceDef, uid: int, saved: Variant) -> Snare:
	var cfg := _trap(piece.id)
	var animal: AnimalDef = null
	if not cfg.is_empty():
		animal = ContentDB.animal(StringName(str(cfg.animal)))
	if animal == null:
		return null
	var kinds: Dictionary = ContentDB.tuning("animals").get("kinds", {})
	var s := Snare.new()
	s.uid = uid
	s.piece = piece.id
	if piece.scene != "":
		s.look = look_of(piece)
	if not kinds.has(String(animal.id)) and not animal.drops.is_empty():
		var item := ContentDB.item(StringName(str(animal.drops[0].item)))
		s.catch_look = WorldItem.visual_of(item) if item != null else null
	s.name_key = piece.name_key
	s.collision_layer = 1 << (ResourceSpot.SOFT_LAYER - 1)
	s.collision_mask = 0
	s.setup(
		animal,
		(kinds.get(String(animal.id), {}) as Dictionary).get("look", {}),
		int(cfg.uses),
		_game.clock.now_gmin
	)
	if saved is Dictionary:
		s.load_save(saved)
	s.add_child(_block(piece.size_m))
	s.emptied.connect(_take_catch.bind(s))
	return s


## Gives the catch of `s` and sets it again; a worn out one is gone.
func _take_catch(s: Snare) -> void:
	var animal := ContentDB.animal(StringName(str(_trap(s.piece).animal)))
	GameAnimals.give(_game, animal, s.middle(), s.caught_gmin)
	if s.reset(_game.clock.now_gmin):
		return
	pieces.erase(s.uid)
	_clear_ground()
	s.queue_free()
	_game.player.message.emit("msg.snare_worn", {})


func _station(piece: PieceDef) -> CampStation:
	var s := _solid(CampStation.new(), piece) as CampStation
	s.interactable.primary_key = "prompt.use"
	s.used.connect(func() -> void: _open_station(piece.id))
	return s


## `body` with the name, the model and the solid shape of `piece`.
func _solid(body: StaticBody3D, piece: PieceDef) -> StaticBody3D:
	body.set(&"name_key", piece.name_key)
	body.set(&"height_m", piece.size_m.y)
	body.collision_layer = SOLID
	body.collision_mask = 0
	body.add_child(look_of(piece))
	body.add_child(_block(piece.size_m))
	return body


func _rack(piece: PieceDef, saved: Variant) -> CampRack:
	var r := _solid(CampRack.new(), piece) as CampRack
	var recipes := ContentDB.ids("recipes").map(
		func(id: String) -> RecipeDef: return ContentDB.recipe(StringName(id))
	)
	r.setup(piece.id, recipes, maxi(piece.holds, 1), piece.size_m)
	r.clock_now = func() -> float: return _game.clock.now_gmin
	if saved is Array:
		r.load_save(saved)
	r.used.connect(_use_rack.bind(r))
	return r


## Takes down what is dry, or hangs up what is in the hand.
func _use_rack(r: CampRack) -> void:
	_game.crafting.rules.used_station(_id_of(r))
	var dry := r.take_dry()
	if not dry.is_empty():
		var out: Array[ItemStack] = []
		for o in dry:
			out.append(ItemStack.of(ContentDB.item(o.item), int(o.qty), _game.clock.now_gmin))
		GameSpots.hand_over(_game, out, r.middle())
		return
	var player := _game.player
	var held := player.held_stack
	if held != null and r.hang(held.def.id):
		_use_up_held(player)
	elif held != null and r.recipe_for(held.def.id) != null:
		player.message.emit("msg.rack_full", {})
	elif r.next_gmin() >= 0.0:
		player.message.emit("msg.rack_wait", {"h": ceili(r.next_gmin() / 60.0)})
	else:
		player.message.emit("msg.rack_empty", {})


## One piece of what is in the hand is gone.
static func _use_up_held(player: Player) -> void:
	if player.held_slot >= 0:
		player.inventory.remove(player.held_slot, 1)
		return
	player.held_stack.n -= 1
	if player.held_stack.n <= 0:
		player.release_held()


func _barrel(piece: PieceDef, saved: Variant) -> CampBarrel:
	var b := _solid(CampBarrel.new(), piece) as CampBarrel
	b.room_l = float(maxi(piece.holds, 1))
	b.size = piece.size_m
	b.clock_now = func() -> float: return _game.clock.now_gmin
	b.rain_at = func(t: float) -> float: return float(_game.weather.params(t).rain)
	if saved is Dictionary:
		b.load_save(saved)
	b.used.connect(_use_barrel.bind(b))
	return b


## Fills the held container, or drinks from the hands.
func _use_barrel(b: CampBarrel) -> void:
	var player := _game.player
	if b.liters <= 0.0:
		player.message.emit("msg.barrel_empty", {})
	elif player.held_stack != null and b.fill(player.held_stack):
		player.inventory.changed.emit()
	else:
		var cfg := ContentDB.tuning("drink")
		var got := b.sip(float(cfg.liters))
		player.drank.emit(float(cfg.thirst) * got / float(cfg.liters), 0.0)


func _id_of(node: Node3D) -> StringName:
	for uid: int in pieces:
		if pieces[uid].node == node:
			return pieces[uid].id
	return &""


func _trough(piece: PieceDef, saved: Variant) -> CampTrough:
	var t := CampTrough.new()
	if not t.mix.setup(_recipe_at(piece.id), ContentDB.tuning("trough")):
		t.free()
		return null
	if saved is Dictionary:
		t.mix.load_save(saved)
	t.clock_now = func() -> float: return _game.clock.now_gmin
	t.name_key = piece.name_key
	t.collision_layer = SOLID
	t.collision_mask = 0
	t.add_child(look_of(piece))
	t.add_child(_block(piece.size_m))
	t.setup(piece.size_m)
	t.used.connect(_use_trough.bind(t))
	t.add_to_group(SiteStock.TROUGHS)
	return t


## What is made by hand at the station `id`, or null.
static func _recipe_at(id: StringName) -> RecipeDef:
	for r: String in ContentDB.ids("recipes"):
		if ContentDB.recipe(StringName(r)).station == id:
			return ContentDB.recipe(StringName(r))
	return null


func _use_trough(t: CampTrough) -> void:
	if _trough_panel == null:
		_trough_panel = TroughPanel.new()
		_trough_panel.name = "TroughPanel"
		var ui := _game.get_node("UI")
		ui.add_child(_trough_panel)
		ui.move_child(_trough_panel, ui.get_node("PauseMenu").get_index())  # under the pause menu
		_trough_panel.clock_now = func() -> float: return _game.clock.now_gmin
		_trough_panel.speed_of = _mix_speed
		_trough_panel.message.connect(_game.toasts.show_key)
		_trough_panel.mixed.connect(_on_mixed)
		_trough_panel.packed.connect(func() -> void: _open_trough.pack_up())
	_open_trough = t
	_game.crafting.rules.used_station(&"mixing_trough")
	_trough_panel.open_for(t.mix, _game.player.inventory)


func _on_mixed() -> void:
	_open_trough.refresh()
	_game.crafting.rules.has_made(_open_trough.mix.output())


## A tool to dig with makes mixing faster.
func _mix_speed() -> float:
	var cfg := ContentDB.tuning("trough")
	for s: ItemStack in _game.player.inventory.slots:
		if s != null and s.def.tool != null and s.def.tool.tool_class == StringName(cfg.tool):
			return float(cfg.tool_speed)
	return 1.0


func _open_station(id: StringName) -> void:
	_game.crafting.rules.used_station(id)
	_game.book.open_station(id)


## Whether a work place `id` stands within reach of the player.
func near(id: StringName) -> bool:
	var at := _game.player.motor.global_position
	for uid: int in pieces:
		var p: Dictionary = pieces[uid]
		if p.id == id and (p.node as Node3D).global_position.distance_to(at) < WORK_M:
			return true
	return false


## Takes piece `uid` down: what was paid goes to the player, what has no room
## lies at the place. A box must be empty.
func pack(uid: int) -> bool:
	var p: Dictionary = pieces.get(uid, {})
	if p.is_empty():
		return false
	if p.node is CampBox and not (p.node as CampBox).is_empty():
		_game.player.message.emit("msg.box_not_empty", {})
		return false
	if p.node is CampBlock and (p.node as CampBlock).carries():
		_game.player.message.emit("msg.block_carries", {})
		return false
	var node: Node3D = p.node
	if node is Snare and (node as Snare).caught_gmin >= 0.0:
		_take_catch(node as Snare)
		if not pieces.has(uid):
			return true
	var back: Array[ItemStack] = []
	var parts := returned(p.paid, node as FirePlace)
	if node is CampTrough:
		parts.append_array((node as CampTrough).contents())
	elif node is CampRack:
		parts.append_array((node as CampRack).contents())
	for o in parts:
		var def := ContentDB.item(StringName(str(o.item)))
		if def != null:
			back.append(ItemStack.of(def, int(o.qty), _game.clock.now_gmin))
	pieces.erase(uid)
	_clear_ground()
	node.queue_free()
	GameSpots.hand_over(_game, back, node.global_position + Vector3.UP * 0.3)
	return true


## What taking a piece apart gives back: what was paid, but of a fire's wood
## only the pieces still whole in it.
static func returned(paid: Array, fire: FirePlace) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for o: Dictionary in paid:
		var def := ContentDB.item(StringName(str(o.item)))
		if fire == null or def == null or def.fuel_class == &"":
			out.append(o)
	if fire == null:
		return out
	for piece: Array in [fire.fire.tinder] + fire.fire.kindling + fire.fire.fuel:
		if piece.is_empty():
			continue
		var def := ContentDB.item(StringName(str(piece[0])))
		if def != null and float(piece[1]) >= def.fuel_gmin:
			out.append({"item": def.id, "qty": 1})
	return out


## The model of a piece, or a plain round of its size when it has none.
static func look_of(piece: PieceDef) -> Node3D:
	if piece.use == SNARE and piece.scene == "":
		return Snare.model(true)
	if piece.scene != "" and ResourceLoader.exists(piece.scene):
		return ItemLook.apply((load(piece.scene) as PackedScene).instantiate() as Node3D)
	var mesh := CylinderMesh.new()
	mesh.top_radius = piece.size_m.x * 0.45
	mesh.bottom_radius = piece.size_m.x * 0.5
	mesh.height = maxf(piece.size_m.y * 0.5, 0.1)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = mesh.height * 0.5
	return node


static func _block(size: Vector3) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var node := CollisionShape3D.new()
	node.shape = shape
	node.position.y = size.y * 0.5
	return node


## The two slopes and the back wall of a tent of `size`, open toward +Z.
static func canvas_shapes(size: Vector3) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	var half := size.x * 0.5
	var slope := BoxShape3D.new()
	slope.size = Vector3(Vector2(half, size.y).length(), CANVAS_M, size.z)
	for side: float in [-1.0, 1.0]:
		var s := CollisionShape3D.new()
		s.shape = slope
		s.position = Vector3(side * half * 0.5, size.y * 0.5, 0.0)
		s.rotation.z = -side * atan2(size.y, half)
		out.append(s)
	var wall := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for z: float in [0.0, CANVAS_M]:
		points.append(Vector3(-half, 0.0, z))
		points.append(Vector3(half, 0.0, z))
		points.append(Vector3(0.0, size.y, z))
	wall.points = points
	var back := CollisionShape3D.new()
	back.shape = wall
	back.position.z = -size.z * 0.5
	out.append(back)
	return out


## [{"uid", "id", "at": [map x, metres over the ground, map z], "turn":
## [quaternion], "paid", "extra"}].
func to_save() -> Array:
	var out: Array = []
	for uid: int in pieces:
		var p: Dictionary = pieces[uid]
		var node: Node3D = p.node
		if not is_instance_valid(node):
			continue
		var at := node.global_position
		var map := _game.world.world_to_map(at)
		var q := node.global_basis.get_rotation_quaternion()
		var extra: Variant = null
		if node is FirePlace:
			extra = (node as FirePlace).fire.to_save()
		elif node is CampBox:
			extra = (node as CampBox).item_container().to_save()
		elif node is Snare:
			extra = (node as Snare).to_save()
		elif node is CampTrough:
			extra = (node as CampTrough).mix.to_save()
		elif node is CampRack or node is CampBarrel or node is CampLamp:
			extra = node.call(&"to_save")
		(
			out
			. append(
				{
					"uid": uid,
					"id": String(p.id),
					"at": [map.x, at.y - _game.world.height_at(at.x, at.z), map.z],
					"turn": [q.x, q.y, q.z, q.w],
					"paid": p.paid,
					"extra": extra,
				}
			)
		)
	return out


## Sets everything up as it was saved; false when it is no such list.
func load_save(data: Variant) -> bool:
	if data == null:
		return true
	if not data is Array:
		return false
	for uid: int in pieces:
		(pieces[uid].node as Node).queue_free()
	pieces.clear()
	_loading = true
	for e: Variant in data:
		if not e is Dictionary or not e.get("at") is Array or not e.get("turn") is Array:
			continue
		var a: Array = e.at
		var t: Array = e.turn
		if a.size() != 3 or t.size() != 4:
			continue
		var at := _game.world.map_to_world(Vector3(float(a[0]), 0.0, float(a[2])))
		at.y = _game.world.height_at(at.x, at.z) + float(a[1])
		var q := Quaternion(float(t[0]), float(t[1]), float(t[2]), float(t[3])).normalized()
		var paid: Array = e.get("paid", [])
		var made := put(
			StringName(str(e.get("id", ""))),
			Transform3D(Basis(q), at),
			paid,
			int(e.get("uid", 0)),
			e.get("extra")
		)
		if made == null:
			Log.warn("camp", "saved piece %s is not in the content" % e.get("id"))
	_loading = false
	_clear_ground()
	return true
