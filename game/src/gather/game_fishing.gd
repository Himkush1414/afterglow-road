class_name GameFishing
extends RefCounted
## Joins the player's rod with the clock, the weather and the bag.


static func join(game: Game) -> void:
	var rod := game.player.tools.rod
	rod.rng.randomize()
	rod.hour_now = func() -> float: return fposmod(game.clock.now_gmin / 60.0, 24.0)
	rod.rain_now = func() -> float: return float(game.weather.params(game.clock.now_gmin).rain)
	rod.caught.connect(
		func(fish: StringName, at: Vector3) -> void:
			var animal := ContentDB.animal(fish)
			if animal == null:
				return
			var out: Array[ItemStack] = []
			for d: Dictionary in animal.drops:
				var item := ContentDB.item(StringName(d.item))
				if item != null:
					out.append(ItemStack.of(item, int(d.qty), game.clock.now_gmin))
			GameSpots.hand_over(game, out, at)
	)
