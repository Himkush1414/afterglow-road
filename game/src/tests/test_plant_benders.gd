extends TestCase
## Plants are pushed aside round the player, in a wake that closes, and round
## the nearest animals.

var _field: GrassField
var _mat: ShaderMaterial
var _feet := Vector3.INF
var _herd: Array[Vector3] = []
var _node: PlantBenders


func before_each() -> void:
	_field = GrassField.new()
	_mat = ShaderMaterial.new()
	_mat.shader = load(GrassField.SHADER)
	var mesh := QuadMesh.new()
	mesh.material = _mat
	_field.start([mesh, null] as Array[Mesh])
	var fields: Array[GrassField] = [_field]
	_node = PlantBenders.create(
		fields, func() -> Vector3: return _feet, func() -> Array[Vector3]: return _herd
	)


func after_each() -> void:
	_node.free()
	_field.free()
	_feet = Vector3.INF
	_herd.clear()


func _spheres() -> Array:
	var got: Variant = _mat.get_shader_parameter("benders")
	return got if got is Array else []


func test_the_wake_follows_the_player() -> void:
	_node.update(0.1)
	check(_spheres().is_empty(), "nothing without a player")
	_feet = Vector3(10.0, 1.0, 5.0)
	_node.update(0.1)
	check_eq(_spheres()[0], Vector4(10.0, 1.0, 5.0, PlantBenders.FOOT_M), "round the feet")
	_feet.x = 12.0
	_node.update(PlantBenders.WAKE_S)
	var wake: Vector4 = _spheres()[1]
	check(wake.x > 10.5 and wake.x < 11.8, "the wake is behind: %.2f" % wake.x)
	for i in 30:
		_node.update(0.1)
	check_near((_spheres()[1] as Vector4).x, 12.0, 0.01, "and closes")


func test_the_nearest_animals() -> void:
	_feet = Vector3.ZERO
	_herd = [Vector3(20, 0, 0), Vector3(3, 0, 0), Vector3(0, 0, 9), Vector3(200, 0, 0)]
	_node.update(0.1)
	check_eq((_spheres()[2] as Vector4).x, 3.0, "nearest first")
	check_eq((_spheres()[3] as Vector4).z, 9.0, "then the next")
	_herd = [Vector3(200, 0, 0)]
	_node.update(0.1)
	check_eq((_spheres()[2] as Vector4).w, 0.0, "none too far away to see")
