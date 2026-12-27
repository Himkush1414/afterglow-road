class_name LandColours
extends RefCounted
## The colours tree crowns take from the land (crowns.bin of the world files:
## RGBA8, RGB leaf colour, A how far it replaces the painted one), handed to
## the tree shaders (land_colour.gdshaderinc). Which species take part, and
## how far, is in the `trees` tuning (`look.land`).

const FILE := "crowns.bin"
const CELL_M := 8.0


## The colour image of a loaded world; null when it has none or it fails its
## check (then the world's `errors` say why).
static func image(world: WorldData) -> Image:
	if not world.has_layer(FILE):
		return null
	var side := int(round(world.size_m / CELL_M))
	var data := world.read_layer(FILE, side * side * 4)
	if data.is_empty():
		return null
	return Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, data)


## How far a species takes the land's colour (0..1); 0 for one not listed.
static func share(cfg: Dictionary, species: String) -> float:
	var land: Dictionary = (cfg.get("look", {}) as Dictionary).get("land", {})
	return float((land.get("species", {}) as Dictionary).get(species, 0.0))


## The shader value for a world with an image: map side, engine-to-map
## offset, brightness of painted leaves, reach; zero without the tuning.
static func area(world: WorldData, cfg: Dictionary) -> Vector4:
	var land: Dictionary = (cfg.get("look", {}) as Dictionary).get("land", {})
	if land.is_empty():
		return Vector4.ZERO
	return Vector4(world.size_m, world.origin_offset_m, float(land.leaf_light), float(land.reach_m))


## Hands the world's colours to the shaders; crowns keep their painted ones
## when the world or the tuning has none.
static func push(world: WorldData, cfg: Dictionary) -> void:
	var img := image(world)
	var value := area(world, cfg) if img != null else Vector4.ZERO
	if value.x > 0.0:
		RenderingServer.global_shader_parameter_set(
			"crown_map", ImageTexture.create_from_image(img)
		)
	RenderingServer.global_shader_parameter_set("crown_map_area", value)
