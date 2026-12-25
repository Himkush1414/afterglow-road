class_name CrownGaps
extends RefCounted
## Draws the gaps of tree crowns through which the sun reaches the ground
## (crown_gaps.gdshaderinc) into a small tiling texture.

const SIDE := 256
## Squares along one side of the texture; each has one gap at most.
const CELLS := 8
## Width of the half shadow around a fleck (m).
const RIM_M := 0.16
const SEED := 61

static var _texture: ImageTexture
static var _made_for := Vector2.ZERO


## The texture for `gaps` (side of a square in metres, share of the squares
## with a gap); kept, as every tree uses the same one.
static func texture(gaps: Vector2) -> ImageTexture:
	if _texture == null or _made_for != gaps:
		_texture = ImageTexture.create_from_image(image(gaps))
		_made_for = gaps
	return _texture


## White where the light passes.
static func image(gaps: Vector2) -> Image:
	var data := PackedByteArray()
	data.resize(SIDE * SIDE)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for y in CELLS:
		for x in CELLS:
			if gaps.x > 0.0 and rng.randf() < gaps.y:
				_draw(data, Vector2i(x, y), gaps.x, rng)
	return Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_R8, data)


## One gap anywhere in square `cell`, but never over its side: three images of
## the sun that overlap, not one disc. They fade out: a share of the light
## passes near the edge, in grains that the filter of the shadow blends.
static func _draw(
	data: PackedByteArray, cell: Vector2i, side_m: float, rng: RandomNumberGenerator
) -> void:
	var px := SIDE / CELLS
	var r := rng.randf_range(0.17, 0.5)
	var middle := Vector2(rng.randf_range(r, 1.0 - r), rng.randf_range(r, 1.0 - r))
	var a := Vector2.from_angle(rng.randf() * TAU)
	var b := a.rotated(rng.randf_range(1.6, 4.2))
	for y in px:
		for x in px:
			var off := ((Vector2(x, y) + Vector2(0.5, 0.5)) / px - middle) / r
			var edge := minf(
				off.length() - 0.62,
				minf((off - 0.52 * a).length() - 0.46, (off + 0.6 * b).length() - 0.38)
			)
			if edge * r * side_m < RIM_M * (rng.randf() - 0.75):
				data[(cell.y * px + y) * SIDE + cell.x * px + x] = 255
