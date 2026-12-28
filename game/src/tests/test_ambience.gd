extends TestCase
## Ambience targets (19 §2.2, T-19-3): which beds are heard by place, time,
## weather and shelter.

const CFG := {
	"fade_s": 2.0,
	"indoor_from": 0.7,
	"indoor_share": 0.35,
	"indoor_hz": 2500,
	"needle_biomes": [8],
	"gust_ms": 3,
	"gust_gap_s": 4,
	"thunder_far_m": 6000
}

var _a: Ambience


func before_each() -> void:
	_a = Ambience.new()
	tree.root.add_child(_a)
	check(_a.setup(CFG))


func after_each() -> void:
	_a.free()


## A scene with the fields of `with` set.
func _scene(with: Dictionary) -> Ambience.Scene:
	var s := Ambience.Scene.new()
	for key: String in with:
		s.set(key, with[key])
	return s


func _loud(with: Dictionary) -> Dictionary:
	return _a.targets(_scene(with))


func test_all_shares_are_between_none_and_full() -> void:
	for hour in range(0, 24, 3):
		for wind: float in [0.0, 6.0, 20.0]:
			for rain: float in [0.0, 0.5, 1.0]:
				var t := _loud(
					{
						"time_h": float(hour),
						"wind_ms": wind,
						"rain": rain,
						"cover": 0.6,
						"grass": 1.0
					}
				)
				for id: StringName in t:
					check(float(t[id]) >= 0.0 and float(t[id]) <= 1.0, "%s: %s" % [id, t[id]])


func test_wind_beds_follow_its_speed() -> void:
	var calm := _loud({"wind_ms": 2.0})
	var fresh := _loud({"wind_ms": 9.0})
	var storm := _loud({"wind_ms": 18.0})
	check(
		calm[&"wind_low"] > 0.5 and calm[&"wind_mid"] == 0.0 and calm[&"wind_high"] == 0.0, "calm"
	)
	check(fresh[&"wind_mid"] > 0.9 and fresh[&"wind_low"] < 0.05, "fresh")
	check(storm[&"wind_high"] > 0.9 and storm[&"wind_mid"] == 0.0, "storm")
	check(_loud({"wind_ms": 9.0, "exposure": 0.1})[&"wind_mid"] < 0.5, "behind trees")


func test_trees_and_grass() -> void:
	var wood := _loud({"wind_ms": 8.0, "cover": 1.0, "grass": 1.0})
	check(wood[&"wind_trees_leaf"] > 0.6 and wood[&"wind_grass"] == 0.0, "under trees")
	check_eq(wood[&"wind_trees_needle"], 0.0)
	check(_loud({"wind_ms": 8.0, "cover": 1.0, "needles": true})[&"wind_trees_needle"] > 0.6)
	check(_loud({"wind_ms": 8.0, "grass": 1.0})[&"wind_grass"] > 0.6, "in a meadow")


func test_day_and_night() -> void:
	var dawn := _loud({"time_h": 6.5, "cover": 1.0})
	var noon := _loud({"time_h": 13.0, "cover": 1.0})
	var night := _loud({"time_h": 1.0, "cover": 1.0})
	check(dawn[&"amb_birds"] > noon[&"amb_birds"] and noon[&"amb_birds"] > 0.4, "birds")
	check_eq(night[&"amb_birds"], 0.0)
	check(night[&"amb_night"] > 0.9 and noon[&"amb_night"] == 0.0, "insects")
	check_eq(_loud({"time_h": 13.0, "cover": 1.0, "rain": 0.6})[&"amb_birds"], 0.0, "not in rain")


func test_rain_by_what_is_overhead() -> void:
	var open := _loud({"rain": 1.0})
	var wood := _loud({"rain": 1.0, "cover": 1.0})
	var tent := _loud({"rain": 1.0, "roof": "tent", "enclosure": 0.9})
	var hut := _loud({"rain": 1.0, "roof": "timber", "enclosure": 1.0})
	check(open[&"rain_open_heavy"] > 0.9 and open[&"rain_canopy"] == 0.0, "open")
	check(wood[&"rain_canopy"] > 0.9 and wood[&"rain_open_heavy"] < 0.3, "leaves")
	check(tent[&"rain_tent"] > 0.9 and tent[&"rain_roof_timber"] == 0.0, "tent")
	check_near(tent[&"rain_open_heavy"], 0.35, 1e-4, "the rest is dull inside")
	check(hut[&"rain_roof_timber"] > 0.9 and hut[&"indoors"] == 1.0, "hut")


func test_levels_move_to_their_targets() -> void:
	if _a.levels.is_empty():
		return
	_a.scene_now = func() -> Ambience.Scene: return _scene({"wind_ms": 9.0})
	_a._process(0.5)
	check_near(_a.levels[&"wind_mid"], 0.25, 1e-4, "a quarter of the way")
	for i in 5:
		_a._process(0.5)
	check(_a.levels[&"wind_mid"] > 0.9, "there")


func test_every_bed_is_an_event() -> void:
	if ContentDB.tuning("audio").is_empty():
		return
	for id: StringName in (
		Ambience.BEDS + ([&"thunder_near", &"thunder_far", &"wind_gust"] as Array[StringName])
	):
		check(Audio.has(id), id)


func test_a_quiet_night() -> void:
	_a._cfg = CFG.merged({"night_wind": 0.2, "night_insects": 0.1})
	var day := _loud({"wind_ms": 3.0, "cover": 0.8, "time_h": 12.0})
	var night := _loud({"wind_ms": 3.0, "cover": 0.8, "time_h": 0.0})
	for id: StringName in [&"wind_low", &"wind_trees_leaf"]:
		check(night[id] < day[id] * 0.25, "%s %.2f, by day %.2f" % [id, night[id], day[id]])
	check(night[&"amb_night"] <= 0.1, "hardly an insect")
	var storm := _loud({"wind_ms": 14.0, "time_h": 0.0})
	check_near(
		storm[&"wind_high"], _loud({"wind_ms": 14.0})[&"wind_high"], 1e-6, "a storm is heard"
	)


func test_a_gentle_wind_comes_in_spells() -> void:
	check_eq(_a.spell_at(5.0), 1.0, "always, unless asked for")
	_a._cfg = CFG.merged({"spells": {"gap_s": 60.0, "share": 0.4}})
	var still := 0
	var full := 0
	for i in 600:
		var v := _a.spell_at(i * 2.0)
		still += int(v < 0.05)
		full += int(v > 0.6)
	check(still > 200, "silent %d of 600" % still)
	check(full > 100, "heard %d of 600" % full)
