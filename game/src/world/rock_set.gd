class_name RockSet
extends RefCounted
## The large rocks of a region (object kind "rock"): one MultiMesh per model
## and cell, so that the engine culls cells and picks mesh LODs per cell, and
## one static body with the triangle shape of each rock that is large enough
## to stop a person. Rows: [sid, x, y, z, yaw°, scale, drop, moss, level] in
## map coordinates: `drop` metres below y stands the rock's own ground line,
## `level` is that of the lake beside it, when there is one.

## Smaller rocks than this (metres across) stop nobody.
const SOLID_FROM_M := 0.7
## Models are this wide at scale 1.
const MODEL_M := 2.0
## Drawn up to this many times their size, but at least and at most so far.
const SEEN_SIZES := 130.0
const SEEN_M := Vector2(70.0, 520.0)
## Beside no water its level lies this far below.
const NO_WATER_M := -100.0
## Houses are landmarks and stay in sight this far.
const HOUSE_SEEN_M := 1400.0
const HOUSE_M := 8.0


## Adds the drawing and the body of `rocks` ({type id: rows}) to `region`.
static func build(region: Node3D, world: WorldData, kit: RockKit, rocks: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.name = "Rocks"
	body.collision_layer = Region.CLIFF_LAYERS
	body.collision_mask = 0
	body.set_meta(Shelter.KIND_META, "rock")
	region.add_child(body)
	for type_id: String in rocks:
		var cells := {}
		for row: Array in rocks[type_id]:
			var xf := transform_of(world, row)
			if float(row[5]) * MODEL_M >= SOLID_FROM_M:
				var col := CollisionShape3D.new()
				col.shape = kit.shape(type_id)
				col.transform = xf
				body.add_child(col)
			var large := int(float(row[5]) * MODEL_M >= 2.5)
			var key := Vector3i(
				floori(float(row[1]) / Region.CELL_M), floori(float(row[3]) / Region.CELL_M), large
			)
			if not cells.has(key):
				cells[key] = []
			cells[key].append([xf, custom_of(row)])
		for key: Vector3i in cells:
			region.add_child(_draw(kit, type_id, key, cells[key]))


static func _draw(kit: RockKit, type_id: String, key: Vector3i, rocks: Array) -> Node3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = kit.mesh(type_id)
	mm.instance_count = rocks.size()
	var largest := 0.0
	for i in rocks.size():
		mm.set_instance_transform(i, rocks[i][0])
		mm.set_instance_custom_data(i, rocks[i][1])
		largest = maxf(largest, (rocks[i][0] as Transform3D).basis.get_scale().x * MODEL_M)
	var draw := MultiMeshInstance3D.new()
	draw.name = "Rock_%s_%d_%d_%d" % [type_id, key.x, key.y, key.z]
	draw.multimesh = mm
	draw.material_override = kit.object_material(type_id)
	draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	draw.visibility_range_end = seen_m(largest)
	if largest > HOUSE_M and type_id.begins_with(RockKit.RUIN_PREFIX):
		draw.visibility_range_end = HOUSE_SEEN_M
	if largest < 1.0:
		draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return draw


## How far a cell whose largest rock is `size_m` across is drawn, metres.
static func seen_m(size_m: float) -> float:
	return clampf(size_m * SEEN_SIZES, SEEN_M.x, SEEN_M.y) + Region.CELL_M * 0.5


static func transform_of(world: WorldData, row: Array) -> Transform3D:
	var at := world.map_to_world(Vector3(float(row[1]), float(row[2]), float(row[3])))
	var basis := Basis(Vector3.UP, deg_to_rad(float(row[4]))).scaled(Vector3.ONE * float(row[5]))
	return Transform3D(basis, at + Vector3.DOWN * float(row[6]))


## What the shader knows of a rock: moss, tone, then the level of the water
## beside it and the ground at its middle, both above its origin.
static func custom_of(row: Array) -> Color:
	var foot := float(row[2]) - float(row[6])
	var water := float(row[8]) - foot if row.size() > 8 else NO_WATER_M
	return Color(float(row[7]), tone(row), maxf(water, NO_WATER_M), float(row[6]))


## Darker or lighter than others (0..1), always the same for a row.
static func tone(row: Array) -> float:
	return fposmod(sin(float(row[1]) * 12.99 + float(row[3]) * 78.23) * 43758.5, 1.0)


## The ground the larger ones of `rocks` stand on: circles (engine x, engine z,
## radius), a little smaller than the rocks, so that plants grow up to them. A
## long narrow thing, a wall, stands on a row of small ones.
static func circles(world: WorldData, rocks: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	for type_id: String in rocks:
		var narrow := 1.0
		if type_id.begins_with(RockKit.RUIN_PREFIX):
			var size := RockKit.shared().mesh(type_id).get_aabb().size
			narrow = clampf(size.z / size.x, 0.05, 1.0)
		for row: Array in rocks[type_id]:
			var r := float(row[5]) * MODEL_M * 0.5
			if r < SOLID_FROM_M * 0.5:
				continue
			var at := world.map_to_world(Vector3(float(row[1]), 0.0, float(row[3])))
			if narrow > 0.5:
				out.append(Vector3(at.x, at.z, r * 0.82))
				continue
			var along := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(float(row[4])))
			var n := roundi(1.0 / narrow)
			for k in n:
				var p := at + along * r * (2.0 * (k + 0.5) / n - 1.0)
				out.append(Vector3(p.x, p.z, r * narrow * 0.82))
	return out
