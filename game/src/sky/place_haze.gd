class_name PlaceHaze
extends RefCounted
## The air of a kind of land. In a deep old forest one sees less far, the haze
## takes a colour of its own and the light is lower. It hangs between the
## trees: lakes, clearings and the air above the crowns are free of it. It
## comes and goes slowly as the viewer walks in and out.

## The land is looked up at the viewer and at this many points around.
const POINTS := 8
## A step in the amount smaller than this is not worth new values.
const STEP := 0.004
## Who is this far away at once has been moved, not walked.
const JUMP_M := 60.0
## Height over the ground where the haze begins to thin out, and where it ends.
const TOP_M := Vector2(18.0, 55.0)

## The numbers: biomes (ids of the land), reach_m (how far around it is looked
## up), seconds (to come or go), visibility_m, colour and tint (how much of
## the haze takes it), exposure (factor on the light in full haze).
var cfg := {}
## Biome id at engine x and z.
var biome_at: Callable
## Tree cover 0..1 and height of the ground at engine x and z.
var cover_at: Callable
var ground_at: Callable
## 0 none, 1 in the middle of such land.
var amount := 0.0

var _started := false
var _told := -1.0
var _last := Vector3.ZERO


## Moves the amount on by `delta` seconds for a viewer at `eye`. True when it
## has changed enough since the last time to be shown again.
func follow(delta: float, eye: Vector3) -> bool:
	if cfg.is_empty() or not biome_at.is_valid():
		return false
	var want := share_at(eye)
	if not _started or eye.distance_to(_last) > JUMP_M:
		_started = true
		amount = want
	_last = eye
	amount += (want - amount) * (1.0 - exp(-delta / maxf(float(cfg.seconds), 0.01)))
	if absf(amount - _told) < STEP:
		return false
	_told = amount
	return true


## How far 0..1 `eye` is among the trees of such land.
func share_at(eye: Vector3) -> float:
	var sum := _at(eye.x, eye.z)
	for i in POINTS:
		var by := Vector2.from_angle(TAU * i / POINTS) * float(cfg.reach_m)
		sum += _at(eye.x + by.x, eye.z + by.y)
	var share := sum / (POINTS + 1)
	if share > 0.0 and ground_at.is_valid():
		var up := eye.y - float(ground_at.call(eye.x, eye.z))
		share *= 1.0 - smoothstep(TOP_M.x, TOP_M.y, up)
	return share


func _at(x: float, z: float) -> float:
	if not (cfg.biomes as Array).has(float(biome_at.call(x, z))):
		return 0.0
	return smoothstep(0.0, 0.4, float(cover_at.call(x, z))) if cover_at.is_valid() else 1.0


## Fog density of the haze alone at `fog_k` (see SkyDome.fog_density).
func density(fog_k: float) -> float:
	return amount * fog_k / float(cfg.visibility_m) if amount > 0.0 else 0.0


## The fog colour `from` as the haze tints it, as bright as the day is.
func colour(from: Color) -> Color:
	if amount <= 0.0:
		return from
	var own := Color.html(cfg.colour) * from.get_luminance() / 0.5
	own.a = from.a
	return from.lerp(own, amount * float(cfg.tint))


## Factor on the exposure.
func light() -> float:
	return lerpf(1.0, float(cfg.exposure), amount) if amount > 0.0 else 1.0
