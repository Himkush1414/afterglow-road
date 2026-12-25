class_name ResourceSpots
extends Node3D
## Places to gather at, found in the terrain (14 §4, §5): the world is cut in
## cells, and each cell always has the same spots, by the ground there, the
## water near it and the numbers of the "spots" tuning. Cells within range_m
## of the player have bodies. A spot gives its yield by hand or tool, shows
## that it is gathered, and is full again after its game days. Kinds without
## per_ha are placed: their spots come from placed_in. Only what was
## touched is kept, and saved.

## `stacks` came out of a spot at `at` (its middle, engine space).
signal yielded(stacks: Array[ItemStack], at: Vector3)

const KEYS: Array[String] = ["cell_m", "range_m", "gap_m", "slope_max_deg", "kinds"]
const DAY_GMIN := 1440.0
## Tries around a place to find water for a kind that grows near it.
const SHORE_LOOKS := 8
## Directions the ground under the rim of a rock is looked at in.
const RIM_LOOKS := 8
## How far a dry kind placed in the water looks for land, in how many ways,
## and how far from the water's edge it then lies.
const SHORE_M := 16
const SHORE_WAYS := 16
const SHORE_STEP_M := 1.2
## Share of range_m from which loose items are drawn.
const SMALL_SHARE := 0.5

var errors: PackedStringArray = []
## Ground layer at an engine position (&"" on a way).
var layer_at := func(_pos: Vector3) -> StringName: return &""
var depth_of := func(_pos: Vector3) -> float: return 0.0
var minute_now := func() -> float: return 0.0
## The placed spots of a cell: [{id, kind (name), at, yaw, size (0..1)}], or
## null when they are not known yet.
var placed_in := func(_cell: Vector2i) -> Variant: return []
## Whether the condition a drop names holds now.
var condition_met := func(_name: String) -> bool: return false

var _world: WorldData
var _cfg := {}
## Kind name -> {node facts, look, per_ha, ...} (see _read_kind).
var _kinds := {}
## Cell -> its ResourceSpot list.
var _live := {}
## Spot id -> [damage done, game minute it is full again (-1: never, 0: now)].
var _touched := {}
var _origin := Vector2i(1 << 30, 0)
var _waiting: Array[Vector2i] = []


## Uses the "spots" tuning `cfg` over `world`; false with `errors`.
func setup(world: WorldData, cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("spots: missing %s" % key)
	if not errors.is_empty():
		return false
	_world = world
	_cfg = cfg
	_kinds.clear()
	for name: String in cfg.kinds:
		var k := _read_kind(name, cfg.kinds[name])
		if not k.is_empty():
			_kinds[name] = k
	return errors.is_empty()


## The facts of a kind: from its node, or a single loose item.
func _read_kind(name: String, d: Dictionary) -> Dictionary:
	var k := {
		"per_ha": d.get("per_ha", {}),
		"shore_m": float(d.get("shore_m", 0.0)),
		"depth_m": d.get("depth_m", [0.0, 0.0]),
		"look": d.get("look", {}),
		"size": d.get("size", [1, 1]),
		"solid": bool(d.get("solid", false)),
		"dry": bool(d.get("dry", false)),
		"tool_class": &"hand",
		"min_tier": 0,
		"hp": 1.0,
		"by_hand": true,
	}
	if d.has("item"):
		var item := ContentDB.item(StringName(d.item))
		if item == null:
			errors.append("spots: %s: no item %s" % [name, d.item])
			return {}
		k.item = item
		k.name_key = item.name_key
		k.prompt = "prompt.take"
		k.drops = [{"item": d.item, "qty": 1, "chance": 1, "condition": ""}]
		k.regrow_gdays = float(d.regrow_gdays)
		return k
	var node := ContentDB.node(StringName(d.get("node", "")))
	if node == null:
		errors.append("spots: %s: neither an item nor a node" % name)
		return {}
	k.name_key = node.name_key
	k.prompt = str(d.get("prompt", "prompt.gather"))
	k.drops = node.drops
	k.regrow_gdays = node.respawn_gdays
	k.tool_class = node.tool_class
	k.min_tier = node.min_tier
	k.hp = float(node.hp)
	k.by_hand = node.tool_class == &"hand"
	return k


## Makes the cells around `eye` over the next ticks and frees those behind.
func follow(eye: Vector3) -> void:
	if _world == null or _kinds.is_empty():
		return
	var cell_m := float(_cfg.cell_m)
	var here := Vector2i(floori(eye.x / cell_m), floori(eye.z / cell_m))
	if here != _origin:
		_origin = here
		var reach := ceili(float(_cfg.range_m) / cell_m)
		_waiting.clear()
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var c := here + Vector2i(dx, dz)
				if dx * dx + dz * dz <= reach * reach and not _live.has(c):
					_waiting.append(c)
		_waiting.sort_custom(
			func(a: Vector2i, b: Vector2i) -> bool:
				return (a - here).length_squared() < (b - here).length_squared()
		)
		for c: Vector2i in _live.keys():
			if (c - here).length_squared() > (reach + 1) * (reach + 1):
				for s: ResourceSpot in _live[c]:
					s.queue_free()
				_live.erase(c)
	if not _waiting.is_empty():
		var next: Vector2i = _waiting.pop_front()
		var placed: Variant = placed_in.call(next)
		if placed == null:
			_waiting.append(next)
			return
		var all := places(next)
		all.append_array(placed.filter(func(p: Dictionary) -> bool: return _kinds.has(p.kind)))
		_make_cell(next, all)


## The spots of `cell`: [{id, kind (name), at, yaw, size (0..1)}].
func places(cell: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cell_m := float(_cfg.cell_m)
	var gap := float(_cfg.gap_m)
	var rng := Rng.for_key(hash([cell.x, cell.y, "spots"]))
	for name: String in _kinds:
		var k: Dictionary = _kinds[name]
		if k.per_ha.is_empty():
			continue
		var most := 0.0
		for layer: String in k.per_ha:
			most = maxf(most, float(k.per_ha[layer]))
		var expect := most * cell_m * cell_m / 10000.0
		var n := floori(expect) + (1 if rng.randf() < expect - floorf(expect) else 0)
		for i in n:
			# always the same number of draws, so one spot never moves another
			var x := (cell.x + rng.randf()) * cell_m
			var z := (cell.y + rng.randf()) * cell_m
			var keep := rng.randf() * most
			var yaw := rng.randf() * TAU
			var size := rng.randf()
			var at := Vector3(x, 0.0, z)
			if keep >= float(k.per_ha.get(String(layer_at.call(at)), 0.0)):
				continue
			at.y = _world.height_at(x, z)
			if not _fits(k, at) or _crowded(out, at, gap):
				continue
			var id := "%d:%d:%s:%d" % [cell.x, cell.y, name, i]
			out.append({"id": id, "kind": name, "at": at, "yaw": yaw, "size": size})
	return out


func _fits(k: Dictionary, at: Vector3) -> bool:
	var depth: float = depth_of.call(at)
	if depth < float(k.depth_m[0]) or depth > float(k.depth_m[1]):
		return false
	var e := 1.0
	var slope := Vector2(
		_world.height_at(at.x + e, at.z) - _world.height_at(at.x - e, at.z),
		_world.height_at(at.x, at.z + e) - _world.height_at(at.x, at.z - e)
	)
	if rad_to_deg(atan(slope.length() / (2.0 * e))) > float(_cfg.slope_max_deg):
		return false
	var shore: float = k.shore_m
	if shore <= 0.0 or depth > 0.0:
		return true
	for i in SHORE_LOOKS:
		var way := Vector3(shore, 0.0, 0.0).rotated(Vector3.UP, TAU * i / SHORE_LOOKS)
		var to := at + way
		to.y = _world.height_at(to.x, to.z)
		if float(depth_of.call(to)) > 0.0:
			return true
	return false


## The nearest dry ground around `at` that is not steep, a step back from the
## water; `at` itself when it is dry, or when there is none within SHORE_M.
func ashore(at: Vector3) -> Vector3:
	if float(depth_of.call(at)) <= 0.0:
		return at
	for ring in range(1, SHORE_M + 1):
		for i in SHORE_WAYS:
			var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / SHORE_WAYS)
			var to := at + way * (ring + SHORE_STEP_M)
			to.y = _world.height_at(to.x, to.z)
			var edge := at + way * ring
			edge.y = _world.height_at(edge.x, edge.z)
			if float(depth_of.call(edge)) <= 0.0 and float(depth_of.call(to)) <= 0.0:
				if absf(to.y - edge.y) < SHORE_STEP_M:
					return to
	return at


static func _crowded(others: Array[Dictionary], at: Vector3, gap: float) -> bool:
	return others.any(
		func(o: Dictionary) -> bool: return (o.at as Vector3).distance_squared_to(at) < gap * gap
	)


func _make_cell(cell: Vector2i, all: Array[Dictionary]) -> void:
	var list: Array[ResourceSpot] = []
	for p in all:
		var k: Dictionary = _kinds[p.kind]
		var s := ResourceSpot.new()
		var pick := hash(p.id)
		s.full = SpotLook.build(k, pick, float(p.size), false)
		s.left = SpotLook.build(k, pick, float(p.size), true)
		var box := SpotLook.bounds(s.full)
		for look: Node3D in [s.full, s.left]:
			if look != null:
				SpotLook.fade_at(
					look, float(_cfg.range_m) * (SMALL_SHARE if k.has("item") else 1.0)
				)
				s.add_child(look)
		s.setup(self, p.id, k, box, SpotLook.hull(s.full) if k.solid else null)
		add_child(s)
		s.global_transform = seat(p.at, float(p.yaw), box, k)
		s.show_state(left_of(p.id, k) > 0.0)
		list.append(s)
	_live[cell] = list


## Where a spot with the bounds `box` stands on uneven ground: a rock goes down
## to the lowest ground under its rim, a heap or a loose thing lies along the
## slope, a plant stays upright.
func seat(at: Vector3, yaw: float, box: AABB, k: Dictionary) -> Transform3D:
	var turn := Basis(Vector3.UP, yaw)
	var r := maxf(box.size.x, box.size.z) * 0.4
	if k.solid:
		var low := at.y
		for i in RIM_LOOKS:
			var way := Vector3(r, 0.0, 0.0).rotated(Vector3.UP, TAU * i / RIM_LOOKS)
			low = minf(low, _world.height_at(at.x + way.x, at.z + way.z))
		return Transform3D(turn, at - Vector3.UP * minf(at.y - low, box.size.y * 0.6))
	if k.look.has("heap") or k.look.is_empty():
		var e := maxf(r, 0.5)
		var rise := Vector2(
			_world.height_at(at.x + e, at.z) - _world.height_at(at.x - e, at.z),
			_world.height_at(at.x, at.z + e) - _world.height_at(at.x, at.z - e)
		)
		var up := Vector3(-rise.x, 2.0 * e, -rise.y).normalized()
		turn = Basis(Quaternion(Vector3.UP, up)) * turn
	return Transform3D(turn, at)


## The share (0..1) a spot still has, full again when its time has come.
func left_of(id: String, k: Dictionary) -> float:
	if not _touched.has(id):
		return 1.0
	var t: Array = _touched[id]
	if float(t[1]) > 0.0 and float(minute_now.call()) >= float(t[1]):
		_touched.erase(id)
		return 1.0
	return clampf(1.0 - float(t[0]) / float(k.hp), 0.0, 1.0)


## A hand or a tool works on `s` with `power`: units of its yield come out
## evenly over its life, by-products and the emptying at the end.
func strike(s: ResourceSpot, power: float) -> void:
	var k := s.kind
	var hp := float(k.hp)
	if left_of(s.id, k) <= 0.0:
		return
	var before := float((_touched.get(s.id, [0.0]) as Array)[0])
	var done := minf(before + power, hp)
	var out: Array[ItemStack] = []
	for i in (k.drops as Array).size():
		var d: Dictionary = k.drops[i]
		var qty := int(d.qty)
		var n := floori(done * qty / hp + 1e-6) - floori(before * qty / hp + 1e-6)
		if i > 0 or float(d.chance) < 1.0 or String(d.condition) != "":
			n = qty if done >= hp and _lucky(s.id, i, d) else 0
		if n > 0:
			out.append_array(_stacks(StringName(d.item), n))
	var ready := 0.0
	if done >= hp:
		var days := float(k.regrow_gdays)
		ready = float(minute_now.call()) + days * DAY_GMIN if days > 0.0 else -1.0
	_touched[s.id] = [done, ready]
	s.show_state(done < hp)
	if not out.is_empty():
		yielded.emit(out, s.global_position + Vector3.UP * 0.3)


func _lucky(id: String, i: int, d: Dictionary) -> bool:
	if String(d.condition) != "" and not condition_met.call(String(d.condition)):
		return false
	var day := floori(float(minute_now.call()) / DAY_GMIN)
	return Rng.for_key(hash([id, i, day])).randf() < float(d.chance)


func _stacks(item: StringName, n: int) -> Array[ItemStack]:
	var out: Array[ItemStack] = []
	var def := ContentDB.item(item)
	while def != null and n > 0:
		var s := ItemStack.of(def, mini(n, maxi(1, def.stack)), minute_now.call())
		n -= s.n
		out.append(s)
	return out


## The live spots (for the debug overlay and tests).
func spots() -> Array[ResourceSpot]:
	var out: Array[ResourceSpot] = []
	for list: Array in _live.values():
		out.append_array(list)
	return out


## Shows spots that have come back since they were gathered.
func refresh() -> void:
	for s in spots():
		if _touched.has(s.id) and s.interactable != null and not s.interactable.enabled:
			if left_of(s.id, s.kind) >= 1.0:
				s.show_state(true)


## {spot id: [damage done, ready game minute]} without those full again.
func to_save() -> Dictionary:
	var now: float = minute_now.call()
	var out := {}
	for id: String in _touched:
		var t: Array = _touched[id]
		if float(t[1]) <= 0.0 or float(t[1]) > now:
			out[id] = t.duplicate()
	return out


## Takes the saved state; false when it is not one.
func load_save(data: Variant) -> bool:
	if not data is Dictionary:
		return data == null
	_touched.clear()
	for id: Variant in data:
		var t: Variant = data[id]
		if t is Array and (t as Array).size() == 2:
			_touched[str(id)] = [float(t[0]), float(t[1])]
	for s in spots():
		s.show_state(left_of(s.id, s.kind) > 0.0)
	return true
