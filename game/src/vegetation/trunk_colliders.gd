class_name TrunkColliders
extends Node3D
## Trunk collision near the players (06 §A5.1): for each tracked body the
## POOL nearest standing trees within RADIUS_M get a capsule on physics
## layer 5 (radius trunk_r_m x scale, height height_m x scale, standing on
## the ground; metadata "tree_id"). With a model the capsule takes the lean
## and radius of the drawn lower trunk, so a swing aimed at the visible trunk
## hits it (trunk_line()); when the model tells its trunk from its branches,
## the drawn trunk itself is solid (trunk_shape()), foot and lean and all, so
## that nobody gets inside what is drawn. The selection runs again once the body
## has moved RESELECT_M. A lying trunk (no crown, lower than LYING_BELOW_M)
## gets a horizontal capsule along its model's main axis, resting on the
## ground; without a model it gets none. Tree chunks within RADIUS_M + PREFETCH_M are read on worker
## threads ahead of the body, so a selection reads no file unless the body
## jumped (spawn, teleport). Each body is a chop ToolTarget (14 §2): a
## strike on a body that holds a tree is announced with `chopped`.

## Tree `tree_id` was struck with `power` by a hitter whose eye is at `from`.
signal chopped(tree_id: int, power: float, from: Vector3)

const POOL := 48
const RADIUS_M := 14.0
const RESELECT_M := 1.0
const LYING_BELOW_M := 1.0
## Physics layer 5: trees (trunks).
const LAYER := 5
## Extra reach of the chunk read-ahead around each body.
const PREFETCH_M := 32.0
## Floats per tree in a decoded chunk: map x, map z (capsule centre; the foot
## of a standing tree), radius, length, id, axis x, axis z (axis 0, 0:
## standing), lean x, lean z (metres sideways per metre up, standing trees),
## its shape in _shapes (-1: a capsule), yaw, scale.
const STRIDE := 12
## Vertices this near the model's ground are the foot of the trunk (m).
const FOOT_M := 0.1
## Trunks from this radius on stand by the lowest ground around their foot,
## which spreads to FOOT_SHARE radii and reaches FOOT_DEPTH radii down.
const THICK_M := 0.6
const FOOT_SHARE := 2.4
const FOOT_DEPTH := 0.3

## tree id -> what ToolTarget.about tells of it.
var about_tree: Callable = func(_id: int) -> Dictionary: return {}

var _field: TreeField
var _world: WorldData
## Per tree type (record model index): [trunk radius m, height m, lying axes,
## trunk lines, shapes] where lying axes is [] for a standing tree, else one
## lying_axis() result per variant, and trunk lines and shapes (into _shapes)
## have one entry per variant of a standing tree; [] when the type gets no
## collider.
var _sizes: Array = []
var _shapes: Array[ConcavePolygonShape3D] = []
## tracked body -> {"at": Vector2 map position of the last selection or NAN,
## "bodies": Array[StaticBody3D]}
var _pools := {}
## Vector2i chunk -> PackedFloat64Array (STRIDE floats per standing tree)
var _cache := {}
## Vector2i chunk -> WorkerThreadPool task id of a read in flight
var _tasks := {}
## Results of finished reads, filled by the workers.
var _done := {}
var _mutex := Mutex.new()


func setup(field: TreeField, world: WorldData, defs: Array) -> void:
	for body: Node3D in _pools.keys():
		untrack(body)
	_field = field
	_world = world
	_sizes.clear()
	_shapes.clear()
	for type in defs.size():
		var d: Dictionary = defs[type]
		var height := float(d.height_m)
		var size := [float(d.trunk_r_m), height, [], [], []]
		if float(d.get("canopy_r_m", 0.0)) <= 0.0 and height < LYING_BELOW_M:
			for mesh in field.variant_meshes(type):
				(size[2] as Array).append(lying_axis(_vertices(mesh)))
			if (size[2] as Array).all(func(a: Array) -> bool: return a.is_empty()):
				size = []
		else:
			var full := field.variant_meshes(type, TreeField.T0)
			for mesh in field.variant_meshes(type):
				(size[3] as Array).append(trunk_line(mesh))
				(size[4] as Array).append(-1)
				var finest := full[(size[3] as Array).size() - 1]
				var shape := trunk_shape(finest)
				if shape != null:
					size[4][-1] = _shapes.size()
					_shapes.append(shape)
		_sizes.append(size)
	_wait_for_reads()
	_cache.clear()


## Keeps trunk colliders around `body` until untrack().
func track(body: Node3D) -> void:
	if _world == null or _pools.has(body):
		return
	var bodies: Array[StaticBody3D] = []
	for i in POOL:
		bodies.append(_new_body())
	_pools[body] = {"at": Vector2(NAN, NAN), "bodies": bodies}
	update(body)


func untrack(body: Node3D) -> void:
	if not _pools.has(body):
		return
	for b: StaticBody3D in _pools[body].bodies:
		b.queue_free()
	_pools.erase(body)


## Tree `tree_id` changed (felled): its chunk is read again, after any read
## already running, and every pool selects again at its next update.
func forget(tree_id: int) -> void:
	var c := _world.tree_chunk_by_index(tree_id >> TreeField.RECORD_BITS)
	if _tasks.has(c):
		WorkerThreadPool.wait_for_task_completion(_tasks[c])
		_tasks.erase(c)
	_collect_reads()
	_cache.erase(c)
	for body: Node3D in _pools:
		_pools[body].at = Vector2(NAN, NAN)


## Enabled colliders of `body` (for tests and the perf overlay).
func colliders_of(body: Node3D) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	if _pools.has(body):
		for b: StaticBody3D in _pools[body].bodies:
			if not (b.get_child(0) as CollisionShape3D).disabled:
				out.append(b)
	return out


func _physics_process(_delta: float) -> void:
	if _world == null:
		return
	# Untyped: a freed body cannot be assigned to a typed variable.
	for body: Variant in _pools.keys():
		if not is_instance_valid(body):
			for b: StaticBody3D in _pools[body].bodies:
				b.queue_free()
			_pools.erase(body)
			continue
		update(body)
	_prefetch()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_wait_for_reads()


## Selects again when `body` moved RESELECT_M since the last selection.
func update(body: Node3D) -> void:
	var pool: Dictionary = _pools[body]
	var m := _world.world_to_grid(body.global_position)
	var at := Vector2(m.x, m.z)
	var last: Vector2 = pool.at
	if not is_nan(last.x) and at.distance_to(last) < RESELECT_M:
		return
	pool.at = at
	_assign(pool.bodies, trees_near(at))


## The trees within RADIUS_M of a map position, nearest first, at most POOL:
## each the STRIDE values of a tree.
func trees_near(at: Vector2) -> Array:
	var found := []
	var lo := _world.tree_chunk_at(Vector3(at.x - RADIUS_M, 0.0, at.y - RADIUS_M))
	var hi := _world.tree_chunk_at(Vector3(at.x + RADIUS_M, 0.0, at.y + RADIUS_M))
	for cz in range(lo.y, hi.y + 1):
		for cx in range(lo.x, hi.x + 1):
			var data := _chunk(Vector2i(cx, cz))
			for o in range(0, data.size(), STRIDE):
				var d2 := Vector2(data[o], data[o + 1]).distance_squared_to(at)
				if d2 <= RADIUS_M * RADIUS_M:
					found.append([d2, o, data])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out := []
	for f: Array in found.slice(0, POOL):
		var data: PackedFloat64Array = f[2]
		var o: int = f[1]
		var t := []
		for k in STRIDE:
			t.append(data[o + k])
		t[4] = int(t[4])
		out.append(t)
	return out


## Standing trees of a chunk: from the cache, from a finished or running
## read (waited for), or read here when nothing asked for it yet.
func _chunk(c: Vector2i) -> PackedFloat64Array:
	_collect_reads()
	if not _cache.has(c) and _tasks.has(c):
		# The wait frees the task's id: it must not be asked about again.
		WorkerThreadPool.wait_for_task_completion(_tasks[c])
		_tasks.erase(c)
		_collect_reads()
	if not _cache.has(c):
		_cache[c] = _read(c)
	return _cache[c]


## Starts reads of the chunks around every body and drops chunks no body
## is near any more.
func _prefetch() -> void:
	_collect_reads()
	var want := {}
	var reach := RADIUS_M + PREFETCH_M
	for body: Node3D in _pools.keys():
		var m := _world.world_to_grid(body.global_position)
		var lo := _world.tree_chunk_at(m - Vector3(reach, 0.0, reach))
		var hi := _world.tree_chunk_at(m + Vector3(reach, 0.0, reach))
		for cz in range(lo.y, hi.y + 1):
			for cx in range(lo.x, hi.x + 1):
				want[Vector2i(cx, cz)] = true
	for c: Vector2i in _cache.keys():
		if not want.has(c):
			_cache.erase(c)
	for c: Vector2i in want:
		if not _cache.has(c) and not _tasks.has(c):
			_tasks[c] = WorkerThreadPool.add_task(_read_task.bind(c), false, "trunk chunk")


func _read_task(c: Vector2i) -> void:
	var data := _read(c)
	_mutex.lock()
	_done[c] = data
	_mutex.unlock()


func _collect_reads() -> void:
	for c: Vector2i in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[c]):
			WorkerThreadPool.wait_for_task_completion(_tasks[c])
			_tasks.erase(c)
	_mutex.lock()
	for c: Vector2i in _done:
		_cache[c] = _done[c]
	_done.clear()
	_mutex.unlock()


func _wait_for_reads() -> void:
	for c: Vector2i in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(_tasks[c])
	_tasks.clear()
	_mutex.lock()
	_done.clear()
	_mutex.unlock()


## How deep a trunk of radius `radius_m` stands at engine x and z of `pos`: on
## the ground there, but a thick one on a slope low enough that its foot does
## not hang over the ground on the lower side.
static func foot_y(world: WorldData, pos: Vector3, radius_m: float) -> float:
	var y := world.height_at(pos.x, pos.z)
	if radius_m < THICK_M:
		return y
	var out := radius_m * FOOT_SHARE
	var low := minf(world.height_at(pos.x - out, pos.z), world.height_at(pos.x + out, pos.z))
	low = minf(low, world.height_at(pos.x, pos.z - out))
	low = minf(low, world.height_at(pos.x, pos.z + out))
	return minf(y, low + radius_m * FOOT_DEPTH)


## Decodes the trees of a chunk that get a collider (any thread: reads only).
func _read(c: Vector2i) -> PackedFloat64Array:
	var data := PackedFloat64Array()
	if c.x < 0 or c.y < 0:
		return data
	var raw := _field.chunk_records(c)
	var ci := _world.tree_chunk_index(c)
	for i in raw.size() / TreeField.RECORD_BYTES:
		var r := TreeField.decode(raw, c, i)
		var size: Array = _sizes[r.model] if r.model < _sizes.size() else []
		if size.is_empty():
			continue
		var id := float((ci << TreeField.RECORD_BITS) | i)
		var scale: float = r.scale
		var radius := float(size[0]) * scale
		var axes: Array = size[2]
		if axes.is_empty():
			var lines: Array = size[3]
			var line: Array = lines[TreeField.record_hash(ci, i) % lines.size()] if lines else []
			var lean := Vector3.ZERO
			var shape: int = size[4][TreeField.record_hash(ci, i) % lines.size()] if lines else -1
			if not line.is_empty() and shape < 0:
				radius = float(line[1]) * scale
				lean = Basis(Vector3.UP, float(r.yaw)) * Vector3(line[0].x, 0.0, line[0].y)
			data.append_array([r.map.x, r.map.y, radius, float(size[1]) * scale, id])
			data.append_array([0.0, 0.0, lean.x, lean.z, shape, r.yaw, scale])
			continue
		# The variant the renderer picks for this record (TreeField.chunk_buffers).
		var lying: Array = axes[TreeField.record_hash(ci, i) % axes.size()]
		if lying.is_empty():
			continue
		var turn := Basis(Vector3.UP, float(r.yaw))
		var dir: Vector2 = lying[0]
		var mid: Vector2 = lying[2]
		var axis := turn * Vector3(dir.x, 0.0, dir.y)
		var centre := turn * Vector3(mid.x, 0.0, mid.y) * scale
		(
			data
			. append_array(
				[
					r.map.x + centre.x,
					r.map.y + centre.z,
					radius,
					float(lying[1]) * scale,
					id,
					axis.x,
					axis.z,
					0.0,
					0.0,
					-1.0,
					0.0,
					scale,
				]
			)
		)
	return data


## Main axis of a lying trunk from its model's vertices (principal axis in
## the horizontal plane): [axis (unit, x z), length m, centre (x z)], or []
## when there are no vertices.
static func lying_axis(vertices: PackedVector3Array) -> Array:
	if vertices.is_empty():
		return []
	var mean := Vector2.ZERO
	for v in vertices:
		mean += Vector2(v.x, v.z)
	mean /= vertices.size()
	var sxx := 0.0
	var szz := 0.0
	var sxz := 0.0
	for v in vertices:
		var d := Vector2(v.x, v.z) - mean
		sxx += d.x * d.x
		szz += d.y * d.y
		sxz += d.x * d.y
	var angle := 0.5 * atan2(2.0 * sxz, sxx - szz)
	var axis := Vector2(cos(angle), sin(angle))
	var lo := INF
	var hi := -INF
	for v in vertices:
		var t := Vector2(v.x, v.z).dot(axis)
		lo = minf(lo, t)
		hi = maxf(hi, t)
	var centre := mean + axis * ((lo + hi) * 0.5 - mean.dot(axis))
	return [axis, hi - lo, centre]


## The drawn lower trunk of a standing tree model: [lean (Vector2 x z, metres
## sideways per metre up), radius m] of the ring the foot vertices are joined
## to, or [] when there is no mesh or that ring is no single trunk (a bush).
static func trunk_line(mesh: Mesh) -> Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return []
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null:
		return []
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var colours := PackedColorArray()
	if arrays[Mesh.ARRAY_COLOR] != null:
		colours = arrays[Mesh.ARRAY_COLOR]
	var ring := {}
	var foot_r := 0.0
	for t in range(0, index.size(), 3):
		var a := vertices[index[t]]
		var b := vertices[index[t + 1]]
		var c := vertices[index[t + 2]]
		if minf(a.y, minf(b.y, c.y)) > FOOT_M:
			continue
		if not colours.is_empty() and _off_trunk(colours, index, t):
			continue
		for v: Vector3 in [a, b, c]:
			if v.y > FOOT_M:
				ring[v] = true
			else:
				foot_r = maxf(foot_r, Vector2(v.x, v.z).length())
	if ring.size() < 3:
		return []
	var mean := Vector3.ZERO
	for v: Vector3 in ring:
		mean += v
	mean /= ring.size()
	var r := 0.0
	for v: Vector3 in ring:
		r += Vector2(v.x - mean.x, v.z - mean.z).length()
	r /= ring.size()
	if r > foot_r:
		return []
	return [Vector2(mean.x, mean.z) / mean.y, r]


## The drawn trunk of a standing tree model without its branches, as a solid
## shape; null when there is none.
static func trunk_shape(mesh: Mesh) -> ConcavePolygonShape3D:
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var arrays := mesh.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_COLOR] == null:
		return null
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	for t in range(0, index.size(), 3):
		if not _off_trunk(arrays[Mesh.ARRAY_COLOR], index, t):
			for k in 3:
				faces.append(vertices[index[t + k]])
	if faces.is_empty():
		return null
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


## Whether a corner of the triangle at `t` is off the trunk: a branch or a
## leaf card (vertex colour B and G, tree_wind.gdshaderinc).
static func _off_trunk(colours: PackedColorArray, index: PackedInt32Array, t: int) -> bool:
	for k in 3:
		var c := colours[index[t + k]]
		if c.b > 0.01 or c.g > 0.01:
			return true
	return false


static func _vertices(mesh: Mesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mesh == null:
		return out
	for s in mesh.get_surface_count():
		out.append_array(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	return out


## Gives the selected trees a collider each; bodies already on a selected
## tree stay where they are, the rest are moved or switched off.
func _assign(bodies: Array[StaticBody3D], trees: Array) -> void:
	var want := {}
	for t: Array in trees:
		want[t[4]] = t
	var free: Array[StaticBody3D] = []
	for b in bodies:
		var id: int = b.get_meta(&"tree_id", -1)
		if want.has(id):
			want.erase(id)
		else:
			free.append(b)
	for id: int in want:
		var t: Array = want[id]
		var b: StaticBody3D = free.pop_back()
		var col := b.get_child(0) as CollisionShape3D
		b.set_meta(&"tree_id", id)
		col.disabled = false
		if int(t[9]) >= 0:
			var foot := _world.grid_to_world(Vector3(t[0], 0.0, t[1]))
			foot.y = foot_y(_world, foot, t[2])
			b.global_transform = Transform3D(Basis(Vector3.UP, t[10]), foot)
			col.shape = _shapes[int(t[9])]
			col.scale = Vector3.ONE * float(t[11])
			continue
		var shape := b.get_meta(&"capsule") as CapsuleShape3D
		col.shape = shape
		col.scale = Vector3.ONE
		var radius: float = t[2]
		var height := maxf(float(t[3]), radius * 2.0)
		shape.radius = radius
		shape.height = height
		var pos := _world.grid_to_world(Vector3(t[0], 0.0, t[1]))
		var ground := _world.height_at(pos.x, pos.z)
		var up := Vector3(t[7], 1.0, t[8]).normalized()
		var basis := Basis(Quaternion(Vector3.UP, up))
		pos.y = foot_y(_world, pos, radius)
		pos += up * height * 0.5
		if radius >= THICK_M:
			pos -= up * radius  # the round end of the capsule goes into the ground
		if t[5] != 0.0 or t[6] != 0.0:  # lying: the capsule's axis (local y) along the trunk
			var along := Vector3(t[5], 0.0, t[6]).normalized()
			basis = Basis(along.cross(Vector3.UP), along, Vector3.UP)
			pos.y = ground + radius
		b.global_transform = Transform3D(basis, pos)
	for b in free:
		(b.get_child(0) as CollisionShape3D).disabled = true
		b.set_meta(&"tree_id", -1)


func _new_body() -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1 << (LAYER - 1)
	b.collision_mask = 0
	var col := CollisionShape3D.new()
	col.shape = CapsuleShape3D.new()
	col.disabled = true
	b.add_child(col)
	b.set_meta(&"tree_id", -1)
	b.set_meta(&"capsule", col.shape)
	var target := ToolTarget.new()
	target.tool_class = &"chop"
	b.add_child(target)
	target.about = func() -> Dictionary: return about_tree.call(b.get_meta(&"tree_id", -1))
	target.struck.connect(_on_struck.bind(b))
	add_child(b)
	return b


func _on_struck(power: float, from: Vector3, b: StaticBody3D) -> void:
	var id: int = b.get_meta(&"tree_id", -1)
	if id >= 0:
		chopped.emit(id, power, from)
