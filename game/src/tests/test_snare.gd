extends TestCase
## Snares (14 §7): the catch rate, hours worked out later as well as at once,
## what is saved, wear, and neighbours.

const CHANCE := 0.12

var _made: Array[Node] = []


func after_each() -> void:
	for n in _made:
		n.free()
	_made.clear()


func _rabbit() -> AnimalDef:
	var d := AnimalDef.new()
	d.id = &"rabbit"
	d.active_hours.assign([Vector2i(5, 12), Vector2i(15, 22)])
	return d


func _snare(id: int, now := 0.0) -> Snare:
	var s := Snare.new()
	s.uid = id
	s.setup(_rabbit(), {}, 3, now)
	tree.root.add_child(s)
	_made.append(s)
	return s


## Share of the active hours of `days` days in which one of many snares catches.
func _rate(chance: float) -> float:
	var hours := 0
	var caught := 0
	for id in 40:
		for day in 6:
			for h: int in [5, 8, 11, 15, 18, 21]:
				hours += 1
				var at := day * 24 + h
				caught += int(Snare.first_catch(id, at, at + 1, _rabbit(), chance) == at)
	return float(caught) / hours


func test_t_14_7_catch_rate() -> void:
	check_near(_rate(CHANCE), CHANCE, 0.03, "alone")
	check_near(_rate(CHANCE * 0.5), CHANCE * 0.5, 0.02, "with a neighbour")


func test_nothing_is_caught_outside_the_animals_hours() -> void:
	for day in 5:
		check_eq(Snare.first_catch(3, day * 24 + 12, day * 24 + 15, _rabbit(), 1.0), -1, "midday")
		check_eq(Snare.first_catch(3, day * 24 + 22, day * 24 + 29, _rabbit(), 1.0), -1, "night")
	check_eq(Snare.first_catch(3, 0, 24, _rabbit(), 1.0), 5, "the first hour it is about")


func test_looking_often_or_late_gives_the_same_catch() -> void:
	for id in 8:
		var often := _snare(id)
		var late := _snare(id)
		for quarter in range(1, 4 * 24 * 10):
			often.look_in(quarter * 15.0, CHANCE)
		late.look_in(10.0 * 1440.0, CHANCE)
		check_eq(often.caught_gmin, late.caught_gmin, "snare %d" % id)


func test_only_full_hours_after_it_was_set_count() -> void:
	var s := _snare(1, 5.0 * 60.0 + 20.0)
	s.look_in(6.0 * 60.0, 1.0)
	check_eq(s.caught_gmin, -1.0, "20 minutes late for the first hour")
	s.look_in(7.0 * 60.0, 1.0)
	check_eq(s.caught_gmin, 7.0 * 60.0, "caught in the next one")
	check_eq(s.interactable.primary_key, "prompt.take_catch")


func test_a_net_shows_the_thing_it_caught() -> void:
	var s := Snare.new()
	s.look = Node3D.new()
	s.catch_look = Node3D.new()
	s.setup(_rabbit(), {}, 3, 0.0)
	tree.root.add_child(s)
	check(not s.catch_look.is_visible_in_tree(), "empty at first")
	s.look_in(600.0, 1.0)
	check(s.catch_look.is_visible_in_tree(), "it hangs in the net")
	s.free()


func test_it_wears_out_and_is_saved() -> void:
	var s := _snare(1)
	s.look_in(600.0, 1.0)
	var copy := _snare(1)
	copy.load_save(s.to_save())
	check_eq(copy.caught_gmin, s.caught_gmin, "the catch is saved")
	check(copy.reset(600.0), "one of three")
	check_eq(copy.caught_gmin, -1.0, "set again")
	check(copy.reset(600.0), "two of three")
	check(not copy.reset(600.0), "worn out")


func test_a_near_neighbour_counts() -> void:
	var a := _snare(1)
	var b := _snare(2)
	b.position = Vector3(20, 0, 0)
	var all: Array[Snare] = [a, b]
	check_eq(Camp.near_mult(a, all, 30.0, 0.5), 0.5, "20 m")
	b.position.x = 40.0
	check_eq(Camp.near_mult(a, all, 30.0, 0.5), 1.0, "40 m")
