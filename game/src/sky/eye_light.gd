class_name EyeLight
extends RefCounted
## Eyes that get used to the light. Under trees the picture slowly gets
## brighter; who steps out into the sun is dazzled for a moment, until the
## eye has narrowed again. Works on the exposure alone, so it costs nothing and
## is the same on every renderer.

## Shade is looked up at this many points round the viewer, this far away.
const POINTS := 6
const REACH_M := 7.0

## The numbers: gain (how much brighter in full shade), dark_s and bright_s
## (seconds to get used to shade and to light).
var cfg := {}
## Tree cover 0..1 at engine x and z.
var cover_at: Callable
## 0 used to the open sky, 1 used to full shade.
var used_to := 0.0

var _started := false


## The factor on the exposure for a viewer at `eye`, `delta` seconds later.
## `day` 0..1: how far the sun is up; at night trees make no difference.
func factor(delta: float, eye: Vector3, day: float) -> float:
	if cfg.is_empty() or not cover_at.is_valid():
		return 1.0
	var shade := shade_at(eye) * day
	if not _started:
		_started = true
		used_to = shade
	var seconds := float(cfg.dark_s if shade > used_to else cfg.bright_s)
	used_to += (shade - used_to) * (1.0 - exp(-delta / maxf(seconds, 0.01)))
	return 1.0 + float(cfg.gain) * used_to


## Mean tree cover round `eye`.
func shade_at(eye: Vector3) -> float:
	var sum := float(cover_at.call(eye.x, eye.z))
	for i in POINTS:
		var by := Vector2.from_angle(TAU * i / POINTS) * REACH_M
		sum += float(cover_at.call(eye.x + by.x, eye.z + by.y))
	return smoothstep(0.15, 0.8, sum / (POINTS + 1))
