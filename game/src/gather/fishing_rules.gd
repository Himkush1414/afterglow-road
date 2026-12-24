class_name FishingRules
extends RefCounted
## Where a line can be cast and how long a bite takes (14 §6).
## Numbers: the "fishing" tuning.

const KEYS: Array[String] = [
	"class",
	"min_m",
	"max_m",
	"depth_m",
	"bite_s",
	"low_sun_h",
	"low_sun_mult",
	"rain_from",
	"rain_mult",
	"noon_h",
	"noon_mult",
	"react_s",
	"reel_s",
	"leave_m",
	"cast_s",
	"kinds"
]
## Steps along the view when looking for the water (m).
const STEP_M := 0.25


static func is_complete(cfg: Dictionary) -> bool:
	return cfg.has_all(KEYS)


## The point on the water where a cast from the eye at `from` along `dir`
## lands: the aimed one, moved into the reach of the rod. `water` answers
## surface_y, depth_at and kind_at. INF: no water with fish there.
static func spot(from: Vector3, dir: Vector3, water: Object, cfg: Dictionary) -> Vector3:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if water == null or flat.length() < 0.05:
		return Vector3.INF
	var most := float(cfg.max_m)
	var far := most
	var slope := dir.y / flat.length()
	flat = flat.normalized()
	var d := 0.0
	while d < most:
		var p := from + flat * d + Vector3.UP * slope * d
		if p.y <= float(water.call(&"surface_y", p)):
			far = d
			break
		d += STEP_M
	var at := from + flat * clampf(far, float(cfg.min_m), most)
	if fish_at(at, water, cfg) == &"":
		return Vector3.INF
	at.y = float(water.call(&"surface_y", at))
	return at if from.y > at.y and from.y - at.y <= most else Vector3.INF


## The animal id that bites at `at`; "" for none.
static func fish_at(at: Vector3, water: Object, cfg: Dictionary) -> StringName:
	if float(water.call(&"depth_at", at)) < float(cfg.depth_m):
		return &""
	return StringName(str((cfg.kinds as Dictionary).get(String(water.call(&"kind_at", at)), "")))


## Seconds until a bite at `hour` (0..24) in `rain` (0..1).
static func bite_in_s(
	rng: RandomNumberGenerator, hour: float, rain: float, cfg: Dictionary
) -> float:
	var out := rng.randf_range(float(cfg.bite_s[0]), float(cfg.bite_s[1]))
	for span: Array in cfg.low_sun_h:
		if hour >= float(span[0]) and hour < float(span[1]):
			out *= float(cfg.low_sun_mult)
	if hour >= float(cfg.noon_h[0]) and hour < float(cfg.noon_h[1]):
		out *= float(cfg.noon_mult)
	if rain >= float(cfg.rain_from):
		out *= float(cfg.rain_mult)
	return out
