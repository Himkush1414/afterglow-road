class_name Snare
extends StaticBody3D
## A noose the player set for small animals (14 §7). For every full game hour
## its animal is about, it may catch one; the hours are worked out from the
## clock when somebody asks, so it also catches while the player is far away
## or asleep, and the same hours always give the same catch. What it caught
## is taken with a tap; after some catches it is worn out.
## Numbers: the "snares" tuning.

## The hand is on it and it holds something.
signal emptied
## Asked to be packed up.
signal packed

const KEYS: Array[String] = ["animal", "uses", "most", "near_m", "near_mult", "layers"]
const WOOD := Color("#5a4632")
const CORD := Color("#a08a63")

var uid := 0
var name_key := ""
## The piece it was set up as, and its model when it is not a noose.
var piece := &"snare"
var look: Node3D
## What hangs in it after a catch when the animal has no body of its own.
var catch_look: Node3D
## Game minute of the catch; -1: it is set and empty.
var caught_gmin := -1.0
## Catches it still survives.
var left := 1
var interactable := Interactable.new()

var _animal: AnimalDef
var _look := {}
## First full game hour (since the start of time) not worked out yet.
var _next_hour := 0
var _set := Node3D.new()
var _sprung := Node3D.new()


func setup(animal: AnimalDef, look: Dictionary, uses: int, now_gmin: float) -> void:
	_animal = animal
	_look = look
	left = uses
	_next_hour = ceili(now_gmin / 60.0)


func _ready() -> void:
	interactable.name_key = name_key
	interactable.hold_key = "prompt.pack"
	add_child(interactable)
	if look != null:
		add_child(look)
	else:
		_set.add_child(model(true))
		_sprung.add_child(model(false))
	var body: Node3D = catch_look
	if not _look.is_empty():
		body = AnimalBody.new()
		(body as AnimalBody).setup(_look)
		body.rotation.z = PI * 0.5
	if body != null:
		# in a noose it lies on the ground, in a net or basket it hangs halfway up
		var up := 0.05 if look == null else WorldItem.bounds_of(look).get_center().y
		body.position = Vector3(0.0, up, 0.1)
		_sprung.add_child(body)
	add_child(_set)
	add_child(_sprung)
	_show()


## Works out the full hours up to `now_gmin`; `chance` per hour.
func look_in(now_gmin: float, chance: float) -> void:
	if caught_gmin >= 0.0:
		return
	var until := floori(now_gmin / 60.0)
	var hour := first_catch(uid, _next_hour, until, _animal, chance)
	_next_hour = maxi(_next_hour, until)
	if hour >= 0:
		caught_gmin = (hour + 1) * 60.0
		_show()


## The first hour from `from` up to before `until` in which snare `id`
## catches `animal`; -1: none.
static func first_catch(id: int, from: int, until: int, animal: AnimalDef, chance: float) -> int:
	for h in range(from, until):
		if Animals.is_about(animal, h % 24) and Rng.for_save_key(hash([id, h])).randf() < chance:
			return h
	return -1


## Where the hand reaches to (the Player's take action).
func middle() -> Vector3:
	return global_position + Vector3.UP * 0.1


func gather() -> void:
	if caught_gmin >= 0.0:
		emptied.emit()


## Sets it again after a catch; false when it is worn out.
func reset(now_gmin: float) -> bool:
	left -= 1
	caught_gmin = -1.0
	_next_hour = ceili(now_gmin / 60.0)
	_show()
	return left > 0


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()


func to_save() -> Dictionary:
	return {"next": _next_hour, "caught": caught_gmin, "left": left}


func load_save(d: Dictionary) -> void:
	_next_hour = int(d.get("next", _next_hour))
	caught_gmin = float(d.get("caught", -1.0))
	left = int(d.get("left", left))
	_show()


func _show() -> void:
	var full := caught_gmin >= 0.0
	_set.visible = not full
	_sprung.visible = full
	interactable.primary_key = "prompt.take_catch" if full else ""


## A peg, a springy stick and a cord with a noose: bent down with the noose
## open over the run when `is_set`, else upright with the cord pulled tight.
static func model(is_set: bool) -> Node3D:
	var wood := SurfaceTool.new()
	var cord := SurfaceTool.new()
	for st: SurfaceTool in [wood, cord]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.0, 0.34, 0.0) if is_set else Vector3(0.0, 0.72, -0.24)
	var stick: Array[Vector3] = []
	var foot := Vector3(0.0, -0.05, -0.42)
	var over := Vector3(0.0, 0.62 if is_set else 0.4, -0.4)
	for k in 9:
		var t := k / 8.0
		stick.append(foot.lerp(over, t).lerp(over.lerp(tip, t), t))
	GroundLitter.tube(wood, stick, 0.011, 0.5)
	for x: float in [-0.1, 0.1]:
		var peg: Array[Vector3] = [
			Vector3(x, 0.17, 0.0), Vector3(x, 0.05, 0.0), Vector3(x, -0.06, 0.0)
		]
		GroundLitter.tube(wood, peg, 0.009, 0.5)
	var knot := Vector3(0.0, 0.2, 0.0) if is_set else Vector3(0.0, 0.07, 0.02)
	var line: Array[Vector3] = [tip, tip.lerp(knot, 0.5), knot]
	GroundLitter.tube(cord, line, 0.003, 0.5, 0.0)
	var wide := 0.065 if is_set else 0.035
	var loop: Array[Vector3] = []
	for k in 13:
		var a := TAU * k / 12.0
		loop.append(knot + Vector3(sin(a) * wide, (cos(a) - 1.0) * wide, 0.0))
	GroundLitter.tube(cord, loop, 0.003, 0.5, 0.0)
	var out := Node3D.new()
	for part: Array in [[wood, WOOD], [cord, CORD]]:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[1]
		mat.roughness = 0.9
		var node := MeshInstance3D.new()
		node.mesh = (part[0] as SurfaceTool).commit()
		node.material_override = mat
		out.add_child(node)
	return out
