extends TestCase
## The stars are told how fast the view turns.


func test_the_stars_know_how_fast_the_view_turns() -> void:
	var dome := SkyDome.new()
	dome.material = ShaderMaterial.new()
	dome.material.shader = load("res://shaders/sky.gdshader")
	var looks := Vector3.FORWARD
	dome._follow_turn(0.016, looks)
	check_eq(dome._turn_shown, 0.0, "the first look is no turn")
	for i in 30:
		looks = looks.rotated(Vector3.UP, deg_to_rad(0.5))
		dome._follow_turn(0.016, looks)
	check(dome._turn_shown > 0.9, "31 degrees a second: turning")
	for i in 120:
		dome._follow_turn(0.016, looks)
	check_eq(dome._turn_shown, 0.0, "still again")
	dome.free()
