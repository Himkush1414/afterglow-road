class_name FlowerDrifts
extends RefCounted
## Where which flower of a big field grows: every kind fills patches of its
## own, tens of metres wide, that run into each other. The terrain shader works
## out the same patches from the same noise, so that the colour of the ground
## beyond the plants belongs to the flowers one finds there.

## Kinds the terrain shader has room for.
const MAX_KINDS := 12
## A second, finer noise is added so that kinds do not always follow each other
## in the same order (the shader has the same two numbers).
const FINE_SHARE := 0.22
const FINE_SIZE := 0.37

static var _noise := PackedByteArray()

## Biomes the flowers grow in.
var biomes := PackedInt32Array()
## Metres one repeat of the noise covers.
var size_m := 400.0
## How far plants stray into the neighbouring patch, as a share of all kinds.
var mix := 0.1


## From the "drifts" object of a ground-cover tuning; null without one.
static func create(cfg: Dictionary) -> FlowerDrifts:
	if cfg.is_empty():
		return null
	var d := FlowerDrifts.new()
	d.biomes = PackedInt32Array(cfg.biomes as Array)
	d.size_m = float(cfg.size_m)
	d.mix = float(cfg.mix)
	if _noise.is_empty():
		var image := Terrain.noise_image()
		image.clear_mipmaps()
		_noise = image.get_data()
	return d


## 0..1, spread evenly over the map: which kind grows at map position (x, z).
func at(x: float, z: float) -> float:
	var broad := _sample(x / size_m, z / size_m, 0)
	var fine := _sample(x / (size_m * FINE_SIZE), z / (size_m * FINE_SIZE), 1)
	return fposmod(broad + FINE_SHARE * fine, 1.0)


## The noise as a texture unit reads it: linear between texels, repeating.
static func _sample(u: float, v: float, channel: int) -> float:
	var px := Terrain.NOISE_PX
	var x := u * px - 0.5
	var y := v * px - 0.5
	var i := floori(x)
	var j := floori(y)
	var fx := x - i
	var fy := y - j
	var i0 := posmod(i, px)
	var i1 := posmod(i + 1, px)
	var j0 := posmod(j, px) * px
	var j1 := posmod(j + 1, px) * px
	var a := lerpf(_noise[(j0 + i0) * 4 + channel], _noise[(j0 + i1) * 4 + channel], fx)
	var b := lerpf(_noise[(j1 + i0) * 4 + channel], _noise[(j1 + i1) * 4 + channel], fx)
	return lerpf(a, b, fy) / 255.0


## Numbers for the terrain shader from the whole tuning group `cfg`: per kind
## its colour and the upper end of its share.
static func shader_params(cfg: Dictionary) -> Dictionary:
	var rows := PackedVector4Array()
	rows.resize(MAX_KINDS)
	var drifts: Dictionary = cfg.get("drifts", {})
	if drifts.is_empty() or (cfg.layers as Dictionary).is_empty():
		return {"drift_biome": -1, "drift_kinds": rows, "drift_count": 0}
	var shares: Dictionary = (cfg.layers as Dictionary).values()[0].types
	var total := 0.0
	for name: String in shares:
		total += float(shares[name])
	var sum := 0.0
	var i := 0
	for name: String in shares:
		if i == MAX_KINDS:
			break
		sum += float(shares[name]) / total
		var c := Color.html(cfg.types[name].blades.head_colour).srgb_to_linear()
		rows[i] = Vector4(c.r, c.g, c.b, sum)
		i += 1
	return {
		"drift_biome": int(drifts.biomes[0]),
		"drift_kinds": rows,
		"drift_count": i,
		"drift_size_m": float(drifts.size_m),
		"drift_mix": maxf(float(drifts.mix), 0.01),
		"drift_share": float(drifts.ground_share),
	}
