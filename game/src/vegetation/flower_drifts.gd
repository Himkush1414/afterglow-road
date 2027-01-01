class_name FlowerDrifts
extends RefCounted
## Where which flower of a big field grows: every kind fills patches of its
## own, tens of metres wide, that run into each other. The terrain shader works
## out the same patches from the same noise, so that the colour of the ground
## beyond the plants belongs to the flowers one finds there.

## Kinds the terrain shader has room for.
const MAX_KINDS := 12
## Fields with flowers of their own the terrain shader has room for.
const SETS := 2
## A second, finer noise is added so that kinds do not always follow each other
## in the same order (the shader has the same two numbers).
const FINE_SHARE := 0.22
const FINE_SIZE := 0.37
## Between the patches lies plain meadow: where a noise of its own, mixed from
## a broad and a rough part (sizes as shares of size_m), stays below "open".
const OPEN_SIZES := Vector2(0.71, 0.13)
const OPEN_ROUGH := 0.3
const OPEN_EDGE := 0.09
## Beds the shaders have room for, and the share of its radius in which one ends.
const BEDS := 4
const BED_EDGE := 0.3

static var _noise := PackedByteArray()

## Biomes the flowers grow in.
var biomes := PackedInt32Array()
## Metres one repeat of the noise covers.
var size_m := 400.0
## How far plants stray into the neighbouring patch, as a share of all kinds.
var mix := 0.1
## About this share of the land has no flowers.
var open := 0.0
## Places with flowers of their own choice: {"at" [x, z], "r_m", "from", "to"
## (the kinds whose share lies between them), "more" times as many}.
var beds: Array = []


## From the "drifts" object of a ground-cover tuning; null without one.
## `corner_m`: map coordinate of the corner positions are counted from.
static func create(cfg: Dictionary, corner_m := 0.0) -> FlowerDrifts:
	if cfg.is_empty():
		return null
	var d := FlowerDrifts.new()
	d.biomes = PackedInt32Array(cfg.biomes as Array)
	d.size_m = float(cfg.size_m)
	d.mix = float(cfg.mix)
	d.open = float(cfg.get("open_share", 0.0))
	for bed: Dictionary in cfg.get("beds", []):
		var moved := bed.duplicate()
		moved.at = [float(bed.at[0]) - corner_m, float(bed.at[1]) - corner_m]
		d.beds.append(moved)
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


## 0 on plain meadow, 1 in the middle of the flowers, at map position (x, z).
func grown(x: float, z: float) -> float:
	if open <= 0.0:
		return 1.0
	var broad := _sample(x / (size_m * OPEN_SIZES.x) + 0.31, z / (size_m * OPEN_SIZES.x), 1)
	var rough := _sample(x / (size_m * OPEN_SIZES.y), z / (size_m * OPEN_SIZES.y) + 0.17, 0)
	return smoothstep(open - OPEN_EDGE, open + OPEN_EDGE, lerpf(broad, rough, OPEN_ROUGH))


## The bed at map position (x, z): [how much of it, 0..1, the bed], or [].
func bed_at(x: float, z: float) -> Array:
	for bed: Dictionary in beds:
		var off := Vector2(x - float(bed.at[0]), z - float(bed.at[1])).length() / float(bed.r_m)
		if off < 1.0:
			return [smoothstep(1.0, 1.0 - BED_EDGE, off), bed]
	return []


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


## Numbers for the terrain shader from up to SETS tuning groups, side by side.
static func shader_sets(cfgs: Array[Dictionary], corner_m := 0.0) -> Dictionary:
	var sets: Array[Dictionary] = []
	for i in SETS:
		sets.append(shader_params(cfgs[i] if i < cfgs.size() else {}))
	var kinds := PackedVector4Array()
	for s in sets:
		kinds.append_array(s.drift_kinds as PackedVector4Array)
	var out := {"drift_kinds": kinds}
	for key: String in ["drift_biome", "drift_count"]:
		out[key] = Vector2i(int(sets[0][key]), int(sets[1][key]))
	for key: String in ["drift_size_m", "drift_mix", "drift_share", "drift_far"]:
		out[key] = Vector2(float(sets[0].get(key, 1.0)), float(sets[1].get(key, 1.0)))
	var places := PackedVector4Array()
	var ends := PackedVector2Array()
	for i in mini(cfgs.size(), SETS):
		for bed: Dictionary in cfgs[i].get("drifts", {}).get("beds", []):
			var at := Vector2(float(bed.at[0]), float(bed.at[1])) - Vector2.ONE * corner_m
			places.append(Vector4(at.x, at.y, float(bed.r_m), i))
			ends.append(Vector2(float(bed.from), float(bed.to)))
	places.resize(BEDS)
	ends.resize(BEDS)
	out.drift_beds = places
	out.drift_bed_kinds = ends
	out.drift_open = Vector2(sets[0].get("drift_open", 0.0), sets[1].get("drift_open", 0.0))
	return out


## The numbers of one tuning group `cfg`: per kind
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
		"drift_far": float(drifts.get("far_share", 0.3)),
		"drift_open": float(drifts.get("open_share", 0.0)),
	}
