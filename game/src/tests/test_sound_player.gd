extends TestCase
## The Audio autoload (19 §2, §7): buses, missing ids, the voice limit and
## which one-shot makes room, and the files of the content (T-19-1).

const EVENT := {"n": 1, "bus": "SFX", "db": 0, "pitch": [1, 1], "near_m": 2, "far_m": 40, "rank": 1}


func after_each() -> void:
	Audio.setup(ContentDB.tuning("audio"))


func _with(more: Dictionary) -> Dictionary:
	var e := EVENT.duplicate()
	e.merge(more, true)
	return e


## Events "low", "mid" and "high" by rank with a stream of silence each.
func _rig(voices: int) -> void:
	var events := {
		"low": _with({"rank": 0}), "mid": _with({}), "high": _with({"rank": 5, "bus": "UI"})
	}
	Audio.setup({"voices": [voices, voices], "events": events})
	for id: String in events:
		var wav := AudioStreamWAV.new()
		wav.data = PackedByteArray()
		wav.data.resize(44100)
		Audio._streams[StringName(id)] = [wav] as Array[AudioStream]


func _ranks() -> Array:
	return Audio.playing.map(func(p: Dictionary) -> int: return p.rank)


func test_buses() -> void:
	for b: StringName in Audio.BUSES:
		var i := AudioServer.get_bus_index(b)
		check(i > 0, "bus %s" % b)
		check_eq(AudioServer.get_bus_send(i), &"Master")


func test_an_unknown_event_is_silent() -> void:
	_rig(4)
	Audio.play(&"nothing_like_it")
	check_eq(Audio.playing.size(), 0)
	check(Audio.loop(&"nothing_like_it", tree.root, true) == null)
	Audio.level(null, 1.0)


func test_no_more_voices_than_allowed() -> void:
	_rig(3)
	for i in 30:
		Audio.play(&"mid")
	check_eq(Audio.playing.size(), 3)


func test_the_least_important_makes_room() -> void:
	_rig(3)
	for id: StringName in [&"mid", &"low", &"high"]:
		Audio.play(id)
	Audio.play(&"high")
	check_eq(_ranks(), [1, 5, 5], "the low one went")
	Audio.play(&"low")
	check_eq(_ranks(), [1, 5, 5], "and does not come back over the others")


func test_too_far_is_not_played() -> void:
	_rig(3)
	var cam := Camera3D.new()
	tree.root.add_child(cam)
	cam.make_current()
	Audio.play(&"mid", Vector3(50, 0, 0))
	check_eq(Audio.playing.size(), 0, "out of reach")
	Audio.play(&"mid", Vector3(20, 0, 0))
	check_eq(Audio.playing.size(), 1, "within reach")
	cam.free()


func test_volumes_follow_the_settings() -> void:
	var before: float = Settings.get_value("audio", "sfx")
	Settings.set_value("audio", "sfx", 0.5)
	var bus := AudioServer.get_bus_index(&"SFX")
	check_near(AudioServer.get_bus_volume_db(bus), linear_to_db(0.5), 0.01)
	Settings.set_value("audio", "sfx", 0.0)
	check(AudioServer.is_bus_mute(bus), "off")
	Settings.set_value("audio", "sfx", before)


func test_every_event_has_its_files() -> void:
	var events: Dictionary = ContentDB.tuning("audio").get("events", {})
	for id: String in events:
		check_eq(Audio._files(StringName(id)).size(), int(events[id].n), id)
