class_name GameAnimals
extends Animals
## The animals of the running game: ground from the resource spots, water and
## clock from the game, the player's place and pace, and what skinning gives.

var _game: Game


## Adds the animals to `game` when the content has them; null otherwise.
static func add_to(game: Game, spots: GameSpots) -> GameAnimals:
	var cfg := ContentDB.tuning("animals")
	if cfg.is_empty() or spots == null:
		return null
	var a := GameAnimals.new()
	a.name = "Animals"
	a._game = game
	a.layer_at = spots.layer_at
	a.depth_at = game.water.depth_at
	a.ground_at = game.world.height_at
	a.wind_at = game.wind.vector_at
	a.minute_now = func() -> float: return game.clock.now_gmin
	if not a.setup(cfg):
		Log.warn("animals", "; ".join(a.errors))
	game.add_child(a)
	return a


func _physics_process(delta: float) -> void:
	var p := _game.player
	if p == null or p.motor == null or p.cam == null:
		return
	var pace := 1.0
	if p.motor.crouched:
		pace = float(_cfg.get("crouch_mult", 1.0))
	elif p.motor.sprinting:
		pace = float(_cfg.get("sprint_mult", 1.0))
	step(delta, p.motor.global_position, -p.cam.global_basis.z, pace)
	if not p.tools.arms.released.is_connected(_on_shot):
		p.tools.arms.released.connect(_on_shot)
		p.called.connect(_on_called)


func add(def: AnimalDef, look: Dictionary, at: Vector3) -> Animal:
	var a := super.add(def, look, at)
	a.skinned.connect(_on_skinned.bind(a))
	return a


func _on_shot(shot: Projectile) -> void:
	shot.ended.connect(func(at: Vector3, _t: Node, _d: float) -> void: shot_landed(at))


## What the player blows is heard: animals run from it.
func _on_called(_id: String, reach_m: float) -> void:
	frighten(_game.player.motor.global_position, reach_m)


func _on_skinned(a: Animal) -> void:
	give(_game, a.def, a.global_position + Vector3.UP * 0.3, _game.clock.now_gmin)


## Gives the player what a `def` that died in game minute `gmin` has; its hide
## only to someone with a cutting tool. What has no room lies at `at`.
static func give(game: Game, def: AnimalDef, at: Vector3, gmin: float) -> void:
	var p := game.player
	var knife := has_cutter(p.inventory.slots)
	var hide_item := StringName(str(ContentDB.tuning("animals").get("hide_item", "")))
	var out: Array[ItemStack] = []
	var left := false
	for d: Dictionary in def.drops:
		var item := ContentDB.item(StringName(d.item))
		if item == null:
			continue
		if item.id == hide_item and not knife:
			left = true
			continue
		var n := int(d.qty)
		while n > 0:
			var s := ItemStack.of(item, mini(n, item.stack), gmin)
			n -= s.n
			out.append(s)
	GameSpots.hand_over(game, out, at)
	if left:
		p.message.emit("msg.wrong_tool", {"tool": p.tr("tool.cut")})


## Whether one of `slots` (ItemStack or null) cuts.
static func has_cutter(slots: Array) -> bool:
	return slots.any(
		func(s: ItemStack) -> bool:
			return s != null and s.def.tool != null and s.def.tool.tool_class == &"cut"
	)
