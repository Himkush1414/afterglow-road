extends Node
## Autoload "Audio" (19 §2). Makes the buses, plays one-shots by event id, at a
## place or without one, and gives out loops. At most `voices` one-shots sound
## at once: the least important, then the farthest, makes room. Events come
## from the "audio" tuning; without it, or without its file, a call is silent.

const BUSES: Array[StringName] = [&"Music", &"Ambience", &"SFX", &"UI"]
const SETTING_OF := {&"Music": "music", &"Ambience": "ambience", &"SFX": "sfx", &"UI": "ui"}
const DIR := "assets/audio"
const SILENT_DB := -80.0
## Ceiling of the limiter on the master bus.
const CEILING_DB := -1.0
## No place: heard the same everywhere.
const NOWHERE := Vector3.INF

## One-shots that sound now, oldest first: {node, rank, at}.
var playing: Array[Dictionary] = []

var _events := {}
var _voices := 0
var _streams := {}  # id -> Array[AudioStream]
var _last := {}  # id -> index played last
var _told := {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	setup(ContentDB.tuning("audio"))
	Settings.changed.connect(_on_setting)
	_apply_volumes()


## Takes the "audio" tuning: `voices` [phone, desktop] and `events`.
func setup(cfg: Dictionary) -> void:
	stop_all()
	_streams.clear()
	_told.clear()
	_events = cfg.get("events", {})
	var most: Array = cfg.get("voices", [24, 48])
	_voices = int(most[0 if OS.has_feature("mobile") else 1])


## Plays event `id` once: at `at` in the world, or everywhere. `db` and
## `pitch` add to the event's own.
func play(id: StringName, at := NOWHERE, db := 0.0, pitch := 1.0) -> void:
	var e: Dictionary = _event(id)
	if e.is_empty():
		return
	var ear := _ear()
	var placed := at != NOWHERE
	if placed and ear != NOWHERE and ear.distance_to(at) > float(e.far_m):
		return
	_make_room(int(e.rank))
	if playing.size() >= _voices:
		return
	var node := _player(e, placed)
	node.stream = _pick(id)
	node.volume_db = float(e.db) + db
	var spread: Array = e.pitch
	node.pitch_scale = maxf(_rng.randf_range(float(spread[0]), float(spread[1])) * pitch, 0.05)
	node.process_mode = (Node.PROCESS_MODE_ALWAYS if e.bus == "UI" else Node.PROCESS_MODE_PAUSABLE)
	add_child(node)
	if placed:
		(node as AudioStreamPlayer3D).global_position = at
	node.finished.connect(_ended.bind(node))
	playing.append({"node": node, "rank": int(e.rank), "at": at})
	node.play()


## A loop of event `id` as a child of `parent`, silent until its volume is
## raised with `level`; null without the event. With `placed` it sounds from
## where the parent is.
func loop(id: StringName, parent: Node, placed: bool) -> Node:
	var e: Dictionary = _event(id)
	if e.is_empty():
		return null
	var node := _player(e, placed)
	var stream := _pick(id)
	if stream is AudioStreamWAV:
		stream = stream.duplicate()
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	node.stream = stream
	node.volume_db = SILENT_DB
	node.set_meta(&"db", float(e.db))
	parent.add_child(node)
	return node


## Sets how loud a loop sounds, 0..1 of its own level. A silent loop stops, a
## loop that starts does so at a random point.
func level(node: Node, share: float) -> void:
	if node == null:
		return
	if share < 0.001:
		node.stop()
		return
	node.volume_db = float(node.get_meta(&"db", 0.0)) + linear_to_db(share)
	if not node.playing and node.is_inside_tree():
		node.play(_rng.randf() * node.stream.get_length())


func has(id: StringName) -> bool:
	return _events.has(String(id))


func stop_all() -> void:
	for p in playing:
		(p.node as Node).queue_free()
	playing.clear()


func _event(id: StringName) -> Dictionary:
	if not _events.has(String(id)):
		if not _events.is_empty():
			_tell(id, "no such event")
		return {}
	return _events[String(id)] if not _files(id).is_empty() else {}


func _files(id: StringName) -> Array:
	if _streams.has(id):
		return _streams[id]
	var out: Array[AudioStream] = []
	for i in int(_events[String(id)].n):
		var path := ContentDB.root.path_join("%s/%s_%d.wav" % [DIR, id, i + 1])
		if ResourceLoader.exists(path):
			out.append(load(path))
		else:
			_tell(id, "no file %s" % path)
	_streams[id] = out
	return out


## Any of the event's files but the last one played.
func _pick(id: StringName) -> AudioStream:
	var all := _files(id)
	var i := _rng.randi_range(0, all.size() - 1)
	if all.size() > 1 and i == int(_last.get(id, -1)):
		i = (i + 1) % all.size()
	_last[id] = i
	return all[i]


func _player(e: Dictionary, placed: bool) -> Node:
	var out: Node
	if placed:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = float(e.near_m)
		p.max_distance = float(e.far_m)
		p.attenuation_filter_cutoff_hz = 20500.0  # none: the far sounds are few
		out = p
	else:
		out = AudioStreamPlayer.new()
	out.bus = StringName(e.bus)
	return out


## Stops the least important one-shot when all voices are in use, unless it
## matters more than `rank`.
func _make_room(rank: int) -> void:
	if playing.size() < _voices or playing.is_empty():
		return
	var ear := _ear()
	var worst := -1
	var worst_m := -1.0
	for i in playing.size():
		var p := playing[i]
		if int(p.rank) > rank or (worst >= 0 and int(p.rank) > int(playing[worst].rank)):
			continue
		var m: float = 0.0 if p.at == NOWHERE or ear == NOWHERE else ear.distance_to(p.at)
		if worst < 0 or int(p.rank) < int(playing[worst].rank) or m > worst_m:
			worst = i
			worst_m = m
	if worst >= 0:
		(playing[worst].node as Node).queue_free()
		playing.remove_at(worst)


func _ended(node: Node) -> void:
	for i in playing.size():
		if playing[i].node == node:
			playing.remove_at(i)
			break
	node.queue_free()


func _ear() -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return NOWHERE if cam == null else cam.global_position


func _tell(id: StringName, why: String) -> void:
	if not _told.has(id):
		_told[id] = true
		Log.warn("sound", "%s: %s" % [id, why])


func _make_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")
	if AudioServer.get_bus_effect_count(0) == 0:
		var limit := AudioEffectHardLimiter.new()
		limit.ceiling_db = CEILING_DB
		AudioServer.add_bus_effect(0, limit)


func _on_setting(section: String, _key: String) -> void:
	if section == "audio":
		_apply_volumes()


func _apply_volumes() -> void:
	_volume(0, "master")
	for b in BUSES:
		_volume(AudioServer.get_bus_index(b), SETTING_OF[b])


func _volume(bus: int, key: String) -> void:
	var share := float(Settings.get_value("audio", key))
	AudioServer.set_bus_mute(bus, share <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(share, 0.0001)))


func _notification(what: int) -> void:
	if not is_node_ready() or not Settings.get_value("audio", "mute_on_focus_loss"):
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		AudioServer.set_bus_mute(0, true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_volume(0, "master")
