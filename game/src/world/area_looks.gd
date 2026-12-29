class_name AreaLooks
extends RefCounted
## The colours of a stretch of land: "area_looks" of the tuning, a list of
## looks, each with boxes on the map and a fade around them. A look says how
## light and how colourful greens and everything else are (one coarse map for
## all shaders, area_look.gdshaderinc) and what the air is like for a viewer
## there: sky and haze colours, visibility, exposure. Later looks lie over
## earlier ones; land without a look is as painted.

const CELL_M := 64.0
## The air where no look says otherwise.
const PLAIN := {
	"tint": 0.0, "gain": 1.0, "haze_tint": 0.0, "haze_gain": 1.0, "visibility": 1.0, "exposure": 1.0
}

var looks: Array = []
## Engine to map offset, and where the map begins (map metres).
var offset_m := 0.0
var corner_m := 0.0


## Looks of the tuning, for a world.
static func of(cfg: Array, world: WorldData) -> AreaLooks:
	var a := AreaLooks.new()
	a.looks = cfg
	a.offset_m = world.origin_offset_m
	a.corner_m = world.corner_m
	return a


## How far 0..1 a look holds at map x and z.
static func share(look: Dictionary, x: float, z: float) -> float:
	var best := -INF
	for b: Array in look.boxes:
		var inside := minf(
			minf(x - float(b[0]), float(b[2]) - x), minf(z - float(b[1]), float(b[3]) - z)
		)
		best = maxf(best, inside)
	return smoothstep(-0.5, 0.5, best / maxf(float(look.fade_m), 0.01))


## Light and colour of greens and of the rest at map x and z.
func colours_at(x: float, z: float) -> Vector4:
	var out := Vector4.ONE
	for look: Dictionary in looks:
		var w := share(look, x, z)
		if w > 0.0:
			var g: Array = look.get("greens", [1.0, 1.0])
			var r: Array = look.get("rest", [1.0, 1.0])
			out = out.lerp(Vector4(float(g[0]), float(g[1]), float(r[0]), float(r[1])), w)
	return out


## The map of colours_at for a world with sides of `size_m`.
func image(size_m: float) -> Image:
	var side := maxi(1, int(ceil(size_m / CELL_M)))
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for j in side:
		for i in side:
			var x := corner_m + (i + 0.5) * size_m / side
			var c := colours_at(x, corner_m + (j + 0.5) * size_m / side) * 0.5
			img.set_pixel(i, j, Color(c.x, c.y, c.z, c.w))
	return img


## The air at engine position `eye`: PLAIN and, where a look colours the sky
## or the haze, "zenith", "horizon" and "haze".
func air_at(eye: Vector3) -> Dictionary:
	var out := PLAIN.duplicate()
	for look: Dictionary in looks:
		var w := share(look, eye.x + offset_m, eye.z + offset_m)
		if w <= 0.0 or not look.has("air"):
			continue
		var air: Dictionary = look.air
		for key: String in PLAIN:
			out[key] = lerpf(out[key], float(air.get(key, PLAIN[key])), w)
		for key: String in ["zenith", "horizon", "haze"]:
			if air.has(key):
				var own := Color.html(air[key])
				out[key] = (out[key] as Color).lerp(own, w) if out.has(key) else own
	return out


## The colour `from` pulled to `own`, as bright as before times `gain`.
static func tinted(from: Color, own: Color, tint: float, gain: float) -> Color:
	var a := from.srgb_to_linear()
	var b := own.srgb_to_linear()
	b = b * (a.get_luminance() / maxf(b.get_luminance(), 1e-4))
	var c := a.lerp(b, tint) * gain
	c.a = 1.0
	return c.clamp().linear_to_srgb()


## Hands the map to the shaders; land without looks stays as painted.
func push(size_m: float) -> void:
	var on := not looks.is_empty()
	if on:
		RenderingServer.global_shader_parameter_set(
			"area_look_map", ImageTexture.create_from_image(image(size_m))
		)
	RenderingServer.global_shader_parameter_set(
		"area_look_area", Vector2(size_m if on else 0.0, offset_m - corner_m)
	)
