class_name Caves
extends Node3D
## Hollow places under the land, from caves.json of the content (map metres):
## "rooms" [x, y, z, r] are balls that together hold the air of a cave, "mouths"
## the places where daylight comes in, "holes" [x0, z0, x1, z1] are where the
## ground is open, and "lights" {at, colour, energy, range_m} what shines in
## it: only the nearest few are real lights, the rock has the light of all of
## them painted on. The model of a cave is an entry of the landmarks. "steeps"
## [x0, z0, x1, z1, y] are stretches of land nobody can climb above that height.

const FILE := "caves.json"
const CELL_M := 16.0
## Most openings the ground can have (terrain.gdshader).
const MAX_HOLES := 4
## Deeper than this from every mouth the day begins to fail, and is gone.
const DIM_M := Vector2(22.0, 62.0)
## A body this far beside the air of a cave is in a fold of its rock; one that is
## farther out, up to NEAR_M, came through a wall.
const BESIDE_M := 2.5
const NEAR_M := 10.0
const LIGHTS := 4
const LOOK_S := 0.2
## Seconds in which a light comes up or goes.
const GLOW_S := 0.6

## Rectangles on the map.
var holes: Array[Rect2] = []

var _rooms := {}  # cell -> Array[Vector4] in engine metres
var _balls: Array[Vector4] = []
var _mouths: Array[Vector3] = []
var _steeps: Array[Dictionary] = []
var _glows: Array[Dictionary] = []
var _lamps: Array[OmniLight3D] = []
var _world: WorldData
var _wait_s := 0.0


## Adds the caves of the content to `game` and tells its land, water and sky of
## them; null without their file.
static func add_to(game: Game) -> Caves:
	var doc: Variant = ContentDB.file_data(FILE)
	if not doc is Dictionary:
		return null
	var out := Caves.new()
	out.name = "Caves"
	game.add_child(out)
	out.setup(doc, game.world)
	game.terrain_collision.caves = out
	game.water.caves = out
	game.sky_dome.caves = out
	if game.terrain.is_ready():
		game.terrain.open_ground(out.holes, game.world.corner_m)
	return out


## Tells `player` what holds under the feet and before the eye: the land, and the
## hollows in it (`caves`, or null).
static func guide(player: Player, world: WorldData, caves: Caves) -> void:
	player.motor.land_at = world.height_at
	player.cam.land_at = world.height_at
	player.motor.caves = caves
	player.cam.caves = caves


func setup(doc: Dictionary, world: WorldData) -> void:
	_world = world
	for cave: Dictionary in doc.get("caves", []):
		for r: Array in cave.rooms:
			var at := _engine(r)
			var ball := Vector4(at.x, at.y, at.z, float(r[3]))
			_balls.append(ball)
			for cz in range(_cell(at.z - ball.w), _cell(at.z + ball.w) + 1):
				for cx in range(_cell(at.x - ball.w), _cell(at.x + ball.w) + 1):
					_rooms.get_or_add(Vector2i(cx, cz), []).append(ball)
		for m: Array in cave.mouths:
			_mouths.append(_engine(m))
		for h: Array in cave.holes:
			var from := Vector2(float(h[0]), float(h[1]))
			holes.append(Rect2(from, Vector2(float(h[2]), float(h[3])) - from))
		for l: Dictionary in cave.get("lights", []):
			_glows.append(
				{
					"at": _engine(l.at),
					"colour": Color.html(String(l.colour)),
					"energy": float(l.energy),
					"range": float(l.range_m)
				}
			)
	for s: Array in doc.get("steeps", []):
		var from := Vector2(float(s[0]), float(s[1]))
		var area := Rect2(from, Vector2(float(s[2]), float(s[3])) - from)
		_steeps.append({"area": area, "from_y": float(s[4])})
	for i in LIGHTS:
		var lamp := OmniLight3D.new()
		lamp.light_energy = 0.0
		lamp.visible = false
		lamp.shadow_enabled = false
		add_child(lamp)
		_lamps.append(lamp)


## Is engine position `at` in the air of a cave?
func holds(at: Vector3) -> bool:
	for ball: Vector4 in _rooms.get(Vector2i(_cell(at.x), _cell(at.z)), []):
		if at.distance_squared_to(Vector3(ball.x, ball.y, ball.z)) < ball.w * ball.w:
			return true
	return false


## Where a body that is under the land at `at` belongs: there, in the air of a
## cave or just beside it; in the nearest air, when it came through a wall; and
## Vector3.INF, when no cave is near and the land above is its place.
func home(at: Vector3) -> Vector3:
	if holds(at):
		return at
	var least := NEAR_M
	var out := Vector3.INF
	for ball in _balls:
		var middle := Vector3(ball.x, ball.y, ball.z)
		var off := at.distance_to(middle) - ball.w
		if off < least:
			least = off
			out = at if off < BESIDE_M else middle + (at - middle).normalized() * ball.w * 0.8
	return out


## How far 0..1 `at` is from the light of day: 0 outside and by the mouths.
func deep(at: Vector3) -> float:
	if not holds(at):
		return 0.0
	var least := INF
	for m in _mouths:
		least = minf(least, at.distance_to(m))
	return smoothstep(DIM_M.x, DIM_M.y, least)


## Is the ground open at map x, z?
func is_open(x: float, z: float) -> bool:
	for h in holes:
		if h.has_point(Vector2(x, z)):
			return true
	return false


## Is `at` on land that nobody can climb?
func is_steep(at: Vector3) -> bool:
	if _steeps.is_empty():
		return false
	var m := _world.world_to_map(at)
	for s in _steeps:
		if at.y > float(s.from_y) and (s.area as Rect2).has_point(Vector2(m.x, m.z)):
			return not holds(at)
	return false


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _glows.is_empty():
		return
	_wait_s -= delta
	if _wait_s <= 0.0:
		_wait_s = LOOK_S
		light_up(cam.global_position)
	for lamp in _lamps:
		var want: float = lamp.get_meta(&"want", 0.0)
		lamp.light_energy = move_toward(lamp.light_energy, want, delta / GLOW_S * 4.0)
		lamp.visible = lamp.light_energy > 0.001


## Gives the lamps to the lights nearest to `eye` that reach it.
func light_up(eye: Vector3) -> void:
	var near: Array = []
	if holds(eye):
		near = _glows.filter(
			func(g: Dictionary) -> bool: return eye.distance_to(g.at) < float(g.range) * 1.6
		)
		near.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				return eye.distance_to(a.at) / a.range < eye.distance_to(b.at) / b.range
		)
		near.resize(mini(near.size(), LIGHTS))
	var free: Array[OmniLight3D] = []
	for lamp in _lamps:
		if lamp.has_meta(&"glow") and near.has(lamp.get_meta(&"glow")):
			near.erase(lamp.get_meta(&"glow"))
			continue
		lamp.set_meta(&"want", 0.0)
		if lamp.light_energy <= 0.001:
			free.append(lamp)
	for g: Dictionary in near:
		if free.is_empty():
			return
		var lamp: OmniLight3D = free.pop_back()
		lamp.set_meta(&"glow", g)
		lamp.set_meta(&"want", g.energy)
		lamp.position = g.at
		lamp.light_color = g.colour
		lamp.omni_range = g.range


func _engine(at: Array) -> Vector3:
	return _world.map_to_world(Vector3(float(at[0]), float(at[1]), float(at[2])))


static func _cell(v: float) -> int:
	return floori(v / CELL_M)
