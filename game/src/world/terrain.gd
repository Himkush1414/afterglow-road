class_name Terrain
extends Node3D
## Draws the whole terrain (05 §5): CDLOD patches selected by TerrainLod, one
## MultiMeshInstance3D, heights and normals sampled in the vertex shader.
## Selection runs when the camera moved more than RESELECT_M or turned more
## than RESELECT_DEG; the shader morphs from that selection's eye and lift,
## so it agrees exactly with the selection between two runs.

const SHADER := "res://shaders/terrain.gdshader"
const RESELECT_M := 4.0
const RESELECT_DEG := 5.0
## Layer textures: <content>/<TEXTURE_DIR>/<TEXTURE_PREFIX><layer>_ah.png and _nra.png.
const TEXTURE_DIR := "assets/textures/terrain"
const TEXTURE_PREFIX := "terrain_"
## Size of the shader's biome-to-layer table and its slope-layer slots.
const BIOME_IDS := 32
const SLOPE_SLOTS := 2
## Layer slots of the shader.
const MAX_LAYERS := 12
const MAX_PATCHES := 10
## Side of the tiling noise image behind wandering borders and patches.
const NOISE_PX := 256
## Texel size of the normal and mask layers (04 §2).
const LAYER_TEXEL_M := 4.0

var lod := TerrainLod.new()
## Collision chunks around tracked bodies, and the fall-through guard
## (made by setup).
var collision: TerrainCollision
var errors: PackedStringArray = []
## Linear mean albedo per layer (empty without layer textures).
var layer_means: Array[Color] = []
## The ground's colour from afar over the whole map; null without one.
var macro_texture: Texture2D
## Selections run so far and the instance count of the last one.
var selections := 0
var instances := 0

var _multimesh := MultiMesh.new()
var _draw: MultiMeshInstance3D
var _material := ShaderMaterial.new()
var _last_eye := Vector3(INF, INF, INF)
var _last_forward := Vector3.ZERO


func _init() -> void:
	# Its MultiMeshes get new sets of instances in any frame: blended with the
	# set before, they would flash in wrong places until the next physics tick.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## Builds the textures and the draw node from a loaded world. Returns false
## and fills `errors` when a file is missing or does not fit.
func setup(world: WorldData) -> bool:
	errors.clear()
	if not lod.setup(world):
		errors.append_array(lod.errors)
		return false
	var r0: Variant = Quality.value("terrain_r0_m")
	lod.set_ranges(float(r0) if r0 != null else TerrainLod.R0_M, TerrainLod.MORPH_START)
	var quads: Variant = Quality.value("terrain_quads")
	var normal_px := int(round(world.size_m / LAYER_TEXEL_M))
	var normals := world.read_layer("normal.bin", normal_px * normal_px * 2)
	var heights := world.read_layer("height.bin", world.samples * world.samples * 2)
	if normals.is_empty() or heights.is_empty():
		errors.append_array(world.errors)
		return false
	# The GPU texture drops the last row and column of samples (05 §5).
	var tex_px := world.samples - 1
	var rows := PackedByteArray()
	for j in tex_px:
		var src := j * world.samples * 2
		rows.append_array(heights.slice(src, src + tex_px * 2))
	var height_img := Image.create_from_data(tex_px, tex_px, false, Image.FORMAT_RG8, rows)
	var normal_img := Image.create_from_data(normal_px, normal_px, false, Image.FORMAT_RG8, normals)
	_material.shader = load(SHADER)
	_material.set_shader_parameter("height_tex", ImageTexture.create_from_image(height_img))
	_material.set_shader_parameter("normal_tex", ImageTexture.create_from_image(normal_img))
	_material.set_shader_parameter("sample_m", world.sample_m)
	_material.set_shader_parameter("origin_offset", world.grid_offset_m)
	_material.set_shader_parameter("size_m", world.size_m)
	_material.set_shader_parameter(
		"height_scale", world.height_of_code(1) - world.height_of_code(0)
	)
	_material.set_shader_parameter("height_offset", -world.height_of_code(0))
	_material.set_shader_parameter("r0", lod.r0)
	_material.set_shader_parameter("morph_start", lod.morph_start)
	var side := int(quads) if quads != null else TerrainLod.PATCH_QUADS
	_material.set_shader_parameter("base_quads", float(side))
	_material.set_shader_parameter("mesh_quads", float(side))
	if not _setup_surface(world):
		return false
	if collision == null:
		collision = TerrainCollision.new()
		add_child(collision)
	collision.setup(world)
	_multimesh.instance_count = 0
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = patch_mesh(side)
	_multimesh.instance_count = TerrainLod.MAX_INSTANCES
	_multimesh.visible_instance_count = 0
	if _draw == null:
		_draw = MultiMeshInstance3D.new()
		add_child(_draw)
	_draw.multimesh = _multimesh
	_draw.material_override = _material
	var shadows: Variant = Quality.value("terrain_shadows")
	_draw.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if shadows == null or shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	# The patches are placed in the shader, so the engine must not cull them.
	var lo := world.height_of_code(0)
	_draw.custom_aabb = AABB(
		Vector3(-world.grid_offset_m, lo, -world.grid_offset_m),
		Vector3(world.size_m, world.height_of_code(65535) - lo, world.size_m)
	)
	_last_eye = Vector3(INF, INF, INF)
	return true


## Ground wetness 0..1 from the weather (darker, smoother ground).
func set_wetness(value: float) -> void:
	_material.set_shader_parameter("wetness", clampf(value, 0.0, 1.0))


## Opens the ground near the viewer at `holes` (map metres, see Caves).
func open_ground(holes: Array[Rect2], corner_m: float) -> void:
	var boxes: Array[Vector4] = []
	for h: Rect2 in holes.slice(0, Caves.MAX_HOLES):
		var from := h.position - Vector2.ONE * corner_m
		boxes.append(Vector4(from.x, from.y, from.x + h.size.x, from.y + h.size.y))
	var count := boxes.size()
	boxes.resize(Caves.MAX_HOLES)
	_material.set_shader_parameter("holes", boxes)
	_material.set_shader_parameter("hole_count", count)


## Wets the ground beside water by its height above it: `levels` from
## Water.levels_image. Nothing without a "wet_band" in the tuning.
func set_water_levels(levels: Image, sea_level: float) -> void:
	var band: Dictionary = ContentDB.tuning("terrain").get("wet_band", {})
	if band.is_empty():
		return
	_material.set_shader_parameter("water_levels", ImageTexture.create_from_image(levels))
	_material.set_shader_parameter("sea_level", sea_level)
	_material.set_shader_parameter(
		"wet_band",
		Vector4(float(band.film_m), float(band.full_m), float(band.gone_m), float(band.ragged_m))
	)
	_material.set_shader_parameter("wet_band_albedo", float(band.albedo))


## A value of the ground's shader, such as a texture other views can use.
func surface(key: String) -> Variant:
	return _material.get_shader_parameter(key)


## Number of ground layers drawn (0 when the layer textures are missing).
func layer_count() -> int:
	return int(_material.get_shader_parameter("layer_count"))


## Ground surface (05 §5 fragment): biome cells, way and wet mask, far colour
## and the layer texture arrays, with the rules from the "terrain" tuning.
## A part whose file does not exist (the sample world has no mask or far
## colour; layer textures may not be generated yet) is turned off; a file
## that exists but fails its check fails the setup.
func _setup_surface(world: WorldData) -> bool:
	var cfg := ContentDB.tuning("terrain")
	var cells := world.biome_cells
	var biomes := world.read_layer("biome.bin", cells * cells)
	var mask_px := world.mask_side
	var mask := world.mask()
	if not world.errors.is_empty():
		errors.append_array(world.errors)
		return false
	_material.set_shader_parameter("biome_tex", _texture(cells, Image.FORMAT_R8, biomes))
	_material.set_shader_parameter("biome_cell_m", WorldData.BIOME_CELL_M)
	_material.set_shader_parameter("use_mask", not mask.is_empty())
	if not mask.is_empty():
		_material.set_shader_parameter("mask_tex", _texture(mask_px, Image.FORMAT_RGBA8, mask))
	var macro_path := world.dir + "/macro.png"
	var use_macro := ResourceLoader.exists(macro_path)
	_material.set_shader_parameter("use_macro", use_macro)
	if use_macro:
		macro_texture = with_mipmaps(load(macro_path))
		_material.set_shader_parameter("macro_tex", macro_texture)
	var layers: Array = cfg.get("layers", [])
	var index := {}
	for i in layers.size():
		index[layers[i]] = i
	var table := PackedInt32Array()
	table.resize(BIOME_IDS)
	table.fill(-1)
	var biome_layer: Dictionary = cfg.get("biome_layer", {})
	for key: String in biome_layer:
		if int(key) < BIOME_IDS:
			table[int(key)] = index.get(biome_layer[key], -1)
	var slope_layer := PackedInt32Array([-1, -1])
	var slope_deg := PackedFloat32Array([90.0, 90.0])
	var slopes: Array = cfg.get("slope_layers", [])
	for i in mini(slopes.size(), SLOPE_SLOTS):
		slope_layer[i] = index.get(slopes[i].layer, -1)
		slope_deg[i] = float(slopes[i].deg)
	# Desktop projects the steepest slope layer (rock) triplanar; phones use XZ only.
	var desktop := RenderingServer.get_current_rendering_method() != "mobile"
	var steepest := (
		slope_layer[mini(slopes.size(), SLOPE_SLOTS) - 1] if not slopes.is_empty() else -1
	)
	layer_means.clear()
	var arrays := _layer_arrays(layers, layer_means)
	var tints := layer_tints(layers, cfg.get("layer_tint", {}))
	for i in layer_means.size():
		layer_means[i] *= Color(tints[i].x, tints[i].y, tints[i].z)
	if arrays.is_empty():
		layer_means.clear()
	var p := {
		"biome_layer": table,
		"snow_biome": int(cfg.get("snow_biome", -1)),
		"slope_layer": slope_layer,
		"slope_deg": slope_deg,
		"slope_blend_deg": float(cfg.get("slope_blend_deg", 0.0)),
		"dirt_layer": index.get(cfg.get("dirt_layer", ""), -1),
		"mud_layer": index.get(cfg.get("mud_layer", ""), -1),
		"layer_tint": tints,
		"layer_land": layer_shares(layers, cfg.get("layer_land", {})),
		"layer_tile": layer_tiles(layers, cfg),
		"border_wander_m": float(cfg.get("border_wander_m", 0.0)),
		"broad_variation": float(cfg.get("broad_variation", 0.0)),
		"break_tiling": desktop,
		"ground_noise": ImageTexture.create_from_image(noise_image()),
		"height_blend": float(cfg.get("height_blend", 0.0)),
		"macro_near_m": float(cfg.get("macro_near_m", 0.0)),
		"macro_far_m": float(cfg.get("macro_far_m", 0.0)),
		"wet_albedo": float(cfg.get("wet_albedo", 1.0)),
		"wet_roughness": float(cfg.get("wet_roughness", 1.0)),
		"shore_wet": float(cfg.get("shore_wet", 0.0)),
		"puddle_cover": float(cfg.get("puddle_cover", 0.0)),
		"triplanar_layer": steepest if desktop else -1,
		"layer_count": layers.size() if not arrays.is_empty() else 0,
	}
	p.merge(patch_params(layers, cfg.get("patches", [])))
	p.merge(cover_params(layers, cfg.get("cover", {}), Quality.value("grass_radius_m")))
	var flowers: Array[Dictionary] = [ContentDB.tuning("bloom"), ContentDB.tuning("field_bloom")]
	p.merge(FlowerDrifts.shader_sets(flowers, world.corner_m))
	for key: String in p:
		_material.set_shader_parameter(key, p[key])
	if not arrays.is_empty():
		_material.set_shader_parameter("layer_ah", arrays[0])
		_material.set_shader_parameter("layer_nra", arrays[1])
	return true


## The shader's tint of each of `layers` from {layer: [r, g, b]}; white for
## layers that are not listed.
static func layer_tints(layers: Array, tints: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(MAX_LAYERS)
	out.fill(Vector3.ONE)
	for i in mini(layers.size(), MAX_LAYERS):
		if tints.has(layers[i]):
			var t: Array = tints[layers[i]]
			out[i] = Vector3(float(t[0]), float(t[1]), float(t[2]))
	return out


## A number of each of `layers` from {layer: number}; 0 for the others.
static func layer_shares(layers: Array, shares: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(MAX_LAYERS)
	for i in mini(layers.size(), MAX_LAYERS):
		out[i] = float(shares.get(layers[i], 0.0))
	return out


## The shader's far plants from the "cover" object `cfg` (layers: name ->
## colour and share): they take over around the plants' radius `plants_m` of
## the quality preset, from from_share to to_share of it.
static func cover_params(layers: Array, cfg: Dictionary, plants_m: Variant) -> Dictionary:
	var out := PackedVector4Array()
	out.resize(MAX_LAYERS)
	if cfg.is_empty():
		return {"layer_cover": out, "cover_to_m": 0.0}
	for i in mini(layers.size(), MAX_LAYERS):
		var row: Dictionary = cfg.layers.get(layers[i], {})
		if not row.is_empty():
			var c := Color.html(row.colour).srgb_to_linear()
			out[i] = Vector4(c.r, c.g, c.b, float(row.share))
	var radius := float(plants_m) if plants_m is float or plants_m is int else 0.0
	return {
		"layer_cover": out,
		"cover_from_m": radius * float(cfg.from_share),
		"cover_to_m": maxf(radius * float(cfg.to_share), 0.1),
	}


## Metres one texture repeat covers per layer: `layer_tile_m`, else `tile_m`.
static func layer_tiles(layers: Array, cfg: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(MAX_LAYERS)
	out.fill(float(cfg.get("tile_m", 1.0)))
	var own: Dictionary = cfg.get("layer_tile_m", {})
	for i in mini(layers.size(), MAX_LAYERS):
		out[i] = float(own.get(layers[i], out[i]))
	return out


## Shader numbers of the `patches` rules [{in, layer, size_m, cover, edge}];
## unused slots and unknown layers are -1.
static func patch_params(layers: Array, patches: Array) -> Dictionary:
	var from := PackedInt32Array()
	var to := PackedInt32Array()
	from.resize(MAX_PATCHES)
	from.fill(-1)
	to.resize(MAX_PATCHES)
	to.fill(-1)
	var shape := PackedVector3Array()
	shape.resize(MAX_PATCHES)
	shape.fill(Vector3.ONE)
	for i in mini(patches.size(), MAX_PATCHES):
		var p: Dictionary = patches[i]
		from[i] = layers.find(p["in"])
		to[i] = layers.find(p.layer)
		shape[i] = Vector3(float(p.size_m), float(p.cover), float(p.edge))
	# An empty slot must not even be looked at: some graphics cards then read
	# the layer numbered -1 all the same, and the ground turns white.
	var count := mini(patches.size(), MAX_PATCHES)
	return {"patch_count": count, "patch_in": from, "patch_layer": to, "patch_shape": shape}


## Two tiling noise fields (r, g) whose values are spread evenly over 0..1,
## so that a threshold covers the share of the ground it names.
static func noise_image(px := NOISE_PX) -> Image:
	var out := Image.create_empty(px, px, false, Image.FORMAT_RGBA8)
	var data := PackedByteArray()
	data.resize(px * px * 4)
	data.fill(255)
	for channel in 2:
		var noise := FastNoiseLite.new()
		noise.seed = 71 + channel
		noise.frequency = 6.0 / px
		noise.fractal_octaves = 3
		var raw := noise.get_seamless_image(px, px, false, false, 0.2, false).get_data()
		var below := PackedInt32Array()
		below.resize(256)
		for v in raw:
			below[v] += 1
		for v in range(1, 256):
			below[v] += below[v - 1]
		for i in raw.size():
			data[i * 4 + channel] = below[raw[i]] * 255 / raw.size()
	out.set_data(px, px, false, Image.FORMAT_RGBA8, data)
	out.generate_mipmaps()
	return out


## [albedo+height array, normal+roughness+AO array], or [] when a texture is
## missing or the sizes differ.
static func _layer_arrays(layers: Array, means: Array[Color] = []) -> Array[Texture2DArray]:
	var ah: Array[Image] = []
	var nra: Array[Image] = []
	var size := Vector2i.ZERO
	for name: String in layers:
		for k in 2:
			var path := (
				"%s/%s/%s%s_%s.png"
				% [ContentDB.root, TEXTURE_DIR, TEXTURE_PREFIX, name, ["ah", "nra"][k]]
			)
			if not ResourceLoader.exists(path):
				return []
			var img := (load(path) as Texture2D).get_image()
			if size == Vector2i.ZERO:
				size = img.get_size()
			if img.get_size() != size:
				Log.error("terrain", "%s: %s, expected %s" % [path, img.get_size(), size])
				return []
			(ah if k == 0 else nra).append(img)
			if k == 0:
				means.append(OuterRing.mean_colour(img))
	if layers.is_empty():
		return []
	var out: Array[Texture2DArray] = []
	for images: Array[Image] in [ah, nra]:
		same_format(images)
		var arr := Texture2DArray.new()
		arr.create_from_images(images)
		out.append(arr)
	return out


## The picture `tex` with mipmaps: as it is when it was imported compressed (a
## quarter of the video memory), otherwise a copy that has them.
static func with_mipmaps(tex: Texture2D) -> Texture2D:
	var img := tex.get_image()
	if img.has_mipmaps():
		return tex
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Images of one array must share a format. Imported with block compression
## and mipmaps they stay as they are (a quarter of the video memory);
## otherwise all are unpacked to RGBA8 with new mipmaps.
static func same_format(images: Array[Image]) -> void:
	var first := images[0]
	if images.all(
		func(i: Image) -> bool:
			return i.is_compressed() and i.has_mipmaps() and i.get_format() == first.get_format()
	):
		return
	for img in images:
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()


static func _texture(px: int, format: int, data: PackedByteArray) -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_from_data(px, px, false, format, data))


## The terrain height texture (RG8 codes) shared with the water shader.
func height_texture() -> Texture2D:
	return _material.get_shader_parameter("height_tex")


## The node that draws the patches (null before setup).
func draw_node() -> MultiMeshInstance3D:
	return _draw


func is_ready() -> bool:
	return _draw != null


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null and is_ready():
		update_for(cam)


## Re-selects when `cam` moved or turned past the thresholds. Returns true
## when a selection ran.
func update_for(cam: Camera3D) -> bool:
	var pos := cam.global_position
	var forward := -cam.global_basis.z
	var turned := _last_forward.angle_to(forward) > deg_to_rad(RESELECT_DEG)
	if pos.distance_to(_last_eye) <= RESELECT_M and not turned:
		return false
	_last_eye = pos
	_last_forward = forward
	instances = lod.select(pos, culling_planes(cam))
	_multimesh.visible_instance_count = instances
	if instances > 0:
		_multimesh.buffer = lod.buffer
	_material.set_shader_parameter("eye", lod.eye)
	_material.set_shader_parameter("lift", lod.lift)
	selections += 1
	return true


## The camera frustum widened so that nothing it can see before the next
## selection is culled: the field of view grows by twice the turn threshold
## and every plane moves out by the move threshold. No far plane: a turn
## reaches past it, and the GPU clips beyond it anyway.
static func culling_planes(cam: Camera3D) -> Array[Plane]:
	var size := cam.get_viewport().get_visible_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	var proj := Projection.create_perspective(
		minf(cam.fov + 2.0 * RESELECT_DEG, 179.0),
		aspect,
		cam.near,
		cam.far,
		cam.keep_aspect == Camera3D.KEEP_WIDTH
	)
	var xf := cam.global_transform
	var out: Array[Plane] = []
	for i: int in [
		Projection.PLANE_NEAR,
		Projection.PLANE_LEFT,
		Projection.PLANE_TOP,
		Projection.PLANE_RIGHT,
		Projection.PLANE_BOTTOM
	]:
		var p: Plane = xf * proj.get_projection_plane(i)
		p.d += RESELECT_M
		out.append(p)
	return out


## A flat patch of 1 x 1 with `quads` quads along each side.
static func patch_mesh(quads: int) -> ArrayMesh:
	var n := quads + 1
	var verts := PackedVector3Array()
	for z in n:
		for x in n:
			verts.append(Vector3(float(x) / quads, 0.0, float(z) / quads))
	var idx := PackedInt32Array()
	for z in quads:
		for x in quads:
			var a := z * n + x
			idx.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
