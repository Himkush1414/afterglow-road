extends TestCase
## LandColours: the leaf colour image of a world and what the shaders get.

const CFG := {"look": {"land": {"leaf_light": 0.12, "reach_m": 9.0, "species": {"beech": 0.9}}}}
const FOLDER := "user://land_colours_world"

var _world: WorldData


func before_each() -> void:
	_world = WorldData.new()


func after_each() -> void:
	_world.free()
	if not DirAccess.dir_exists_absolute(FOLDER):
		return
	for f: String in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(f))
	DirAccess.remove_absolute(FOLDER)


## The sample world with a colour image: red, and one green texel at (2, 1).
func _make_world(damaged := false) -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var from := ContentDB.SAMPLE_ROOT + "/world/"
	for f: String in ["height.bin", "biome.bin"]:
		DirAccess.copy_absolute(from + f, FOLDER.path_join(f))
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "meta.json"))
	var side := int(round(float(meta.size_m) / LandColours.CELL_M))
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color8(200, 40, 30, 255))
	img.set_pixel(2, 1, Color8(90, 130, 40, 128))
	var data := img.get_data().compress(FileAccess.COMPRESSION_ZSTD)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	meta.sha256[LandColours.FILE] = "0" if damaged else ctx.finish().hex_encode()
	FileAccess.open(FOLDER.path_join(LandColours.FILE), FileAccess.WRITE).store_buffer(data)
	FileAccess.open(FOLDER.path_join("meta.json"), FileAccess.WRITE).store_string(
		JSON.stringify(meta)
	)


func test_a_world_without_colours_keeps_the_painted_leaves() -> void:
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	check(LandColours.image(_world) == null, "no image")
	check(_world.errors.is_empty(), "and no error")


func test_the_image_of_a_world() -> void:
	_make_world()
	check(_world.load_dir(FOLDER), ", ".join(_world.errors))
	var img := LandColours.image(_world)
	if not check(img != null, "image read: " + ", ".join(_world.errors)):
		return
	check_eq(img.get_width(), int(round(_world.size_m / LandColours.CELL_M)), "texels a side")
	check_eq(img.get_pixel(1, 2).to_rgba32(), Color8(200, 40, 30, 255).to_rgba32(), "x first")
	check_eq(img.get_pixel(2, 1).to_rgba32(), Color8(90, 130, 40, 128).to_rgba32(), "then z")


func test_a_changed_file_is_refused() -> void:
	_make_world(true)
	check(_world.load_dir(FOLDER), "the land itself loads")
	check(LandColours.image(_world) == null, "no image")
	check(not _world.errors.is_empty(), "with an error")


func test_shares_and_shader_value_from_the_tuning() -> void:
	check_eq(LandColours.share(CFG, "beech"), 0.9, "listed species")
	check_eq(LandColours.share(CFG, "pine"), 0.0, "the others stay green")
	check_eq(LandColours.share({}, "beech"), 0.0, "no tuning")
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	var a := LandColours.area(_world, CFG)
	check(
		a.is_equal_approx(Vector4(_world.size_m, _world.origin_offset_m, 0.12, 9.0)),
		"side, offset, leaf light, reach"
	)
	check_eq(LandColours.area(_world, {}), Vector4.ZERO, "off without a tuning")
