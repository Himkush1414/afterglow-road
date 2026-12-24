extends TestCase
## What the air feels like in words (13 §4.4).


func _vitals() -> Vitals:
	var v := Vitals.new()
	v.thermal = Thermal.new()
	check(v.thermal.setup(ContentDB.tuning("thermal")), ", ".join(v.thermal.errors))
	v.climate = Thermal.Conditions.new()
	return v


func test_words_by_felt_temperature() -> void:
	for c: Array in [
		[-3.0, "freezing"],
		[0.0, "cold"],
		[9.9, "cold"],
		[10.0, "cool"],
		[18.0, "comfortable"],
		[26.0, "warm"]
	]:
		check_eq(FeltWords.word(c[0]), "felt." + c[1], "%s degrees" % c[0])


func test_conditions_that_count() -> void:
	if ContentDB.tuning("thermal").is_empty():
		return
	var v := _vitals()
	check_eq(FeltWords.conditions(v), [] as Array[String], "dry and calm")
	v.wetness = 0.5
	v.rain_on = 0.6
	v.climate.wind_eff_ms = 6.0
	check_eq(
		FeltWords.conditions(v), ["cond.wet", "cond.rain", "cond.wind"] as Array[String], "a storm"
	)
	v.wetness = 0.0
	v.rain_on = 0.0
	v.climate.wind_eff_ms = 0.5
	v.climate.shelter = "tent"
	v.climate.enclosure = 0.9
	v.climate.fire_c = 8.0
	check_eq(FeltWords.conditions(v), ["cond.sheltered", "cond.fire"] as Array[String], "in a tent")
	v.climate.enclosure = 0.3
	check(not "cond.sheltered" in FeltWords.conditions(v), "too open to count")


func test_every_word_has_a_text() -> void:
	var keys: Array[String] = ["felt.label", "felt.warm"]
	for w: Array in FeltWords.WORDS:
		keys.append(w[1])
	for c: String in ["wet", "rain", "wind", "sheltered", "fire"]:
		keys.append("cond." + c)
	for k in keys:
		check(tree.root.tr(k) != k, "%s is translated" % k)
