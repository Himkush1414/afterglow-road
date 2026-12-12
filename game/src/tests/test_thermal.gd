extends TestCase
## Thermal model (13 §4.1, §4.2): every term of the felt temperature and
## the clamped warmth rate, from the "thermal" tuning group.

var _cfg := {}
var _t: Thermal


func before_each() -> void:
	_cfg = ContentDB.tuning("thermal")
	_t = Thermal.new()
	check(_t.setup(_cfg), ", ".join(_t.errors))


## Calm, dry, at sea level, at the warmest hour, no garments.
func _plain() -> Thermal.Conditions:
	var c := Thermal.Conditions.new()
	c.hours = float(_cfg.peak_hour)
	return c


func test_setup_needs_every_key() -> void:
	var broken := _cfg.duplicate(true)
	broken.erase("wet_c")
	var t := Thermal.new()
	check(not t.setup(broken), "refused")
	check(t.errors.has("thermal: missing wet_c"), "names the key")


func test_air_follows_the_day_the_weather_and_the_height() -> void:
	var base := float(_cfg.base_c)
	var swing := float(_cfg.swing_c)
	var peak := float(_cfg.peak_hour)
	check_near(_t.base_c(peak), base + swing, 1e-6, "warmest at the peak hour")
	check_near(_t.base_c(peak + 12.0), base - swing, 1e-6, "coldest 12 hours later")
	check_near(_t.base_c(peak + 6.0), base, 1e-6, "mean between")
	var c := _plain()
	c.weather_offset_c = -3.0
	c.height_m = 1000.0
	var want := base + swing - 3.0 - float(_cfg.lapse_c_per_km)
	check_near(_t.air_c(c), want, 1e-6, "offset and one km of height")
	c.height_m = -50.0
	check_near(_t.air_c(c), base + swing - 3.0, 1e-6, "below sea level: no lapse")


func test_felt_terms() -> void:
	var c := _plain()
	var air := _t.air_c(c)
	var clothing := float(_cfg.clothing_base_c)
	check_near(_t.felt_c(c), air + clothing, 1e-6, "base clothing only")
	c.wind_eff_ms = 2.0
	var chill := float(_cfg.chill_c_per_ms) * 2.0
	check_near(_t.felt_c(c), air + clothing - chill, 1e-6, "wind chill")
	c.wind_eff_ms = 1000.0
	var cap := float(_cfg.chill_max_c)
	check_near(_t.felt_c(c), air + clothing - cap, 1e-6, "chill capped")
	c.wind_eff_ms = 0.0
	c.wetness = 0.5
	c.garment_c = 3.0
	var wet := float(_cfg.wet_c) * 0.5
	check_near(_t.felt_c(c), air + clothing + 3.0 - wet, 1e-6, "wetness and garments")
	c.wetness = 0.0
	c.garment_c = 0.0
	c.fire_c = 2.0
	check_near(_t.felt_c(c), air + clothing + 2.0, 1e-6, "fire bonus")
	c.fire_c = 1e6
	check_near(_t.felt_c(c), air + clothing + float(_cfg.fire_max_c), 1e-6, "fire capped")


func test_shelter_needs_enough_enclosure_and_a_known_kind() -> void:
	var table: Dictionary = _cfg.shelter_c
	var need := float(_cfg.shelter_enclosure)
	for kind: String in table:
		check_near(_t.shelter_c(kind, need), float(table[kind]), 1e-6, kind + " enclosed")
		check_eq(_t.shelter_c(kind, need - 0.01), 0.0, kind + " too open")
	check_eq(_t.shelter_c("", 1.0), 0.0, "no shelter")
	check_eq(_t.shelter_c("no_such_kind", 1.0), 0.0, "unknown kind")


func test_warmth_rate_is_clamped_and_cold_scales_losses() -> void:
	var comfort := float(_cfg.comfort_c)
	var per := float(_cfg.warmth_per_c)
	var top := float(_cfg.warmth_max_pgh)
	check_near(_t.warmth_rate(comfort), 0.0, 1e-6, "comfortable")
	check_near(_t.warmth_rate(comfort + 2.0), 2.0 * per, 1e-6, "warming")
	check_near(_t.warmth_rate(comfort - 2.0), -2.0 * per, 1e-6, "cooling")
	check_near(_t.warmth_rate(comfort + 1e4), top, 1e-6, "gain capped")
	check_near(_t.warmth_rate(comfort - 1e4), -top, 1e-6, "loss capped")
	check_near(_t.warmth_rate(comfort - 2.0, 1.5), -3.0 * per, 1e-6, "cold multiplier on a loss")
	check_near(_t.warmth_rate(comfort + 2.0, 1.5), 2.0 * per, 1e-6, "not on a gain")


func test_rain_wets_and_dry_weather_dries() -> void:
	var soak := float(_cfg.rain_soak_gmin)
	var dry := float(_cfg.dry_gmin)
	check_near(_t.wetness_after(0.0, soak, 1.0), 1.0, 1e-6, "full rain soaks in rain_soak_gmin")
	check_near(_t.wetness_after(0.0, soak, 0.5), 0.5, 1e-6, "half the rain, half as wet")
	check_near(_t.wetness_after(0.0, soak, 1.0, 0.5), 0.5, 1e-6, "garment wet-gain multiplier")
	check_eq(_t.wetness_after(0.8, soak, 1.0), 1.0, "not above 1")
	check_near(_t.wetness_after(1.0, dry / 2.0, 0.0), 0.5, 1e-6, "dries in dry_gmin")
	check_near(_t.wetness_after(1.0, dry / 4.0, 0.0, 1.0, 2.0), 0.5, 1e-6, "faster by a fire")
	check_eq(_t.wetness_after(0.1, dry, 0.0), 0.0, "not below 0")
	check_near(
		_t.wetness_after(0.5, dry, 0.01, 1.0, 5.0),
		0.5 + dry * 0.01 / soak,
		1e-6,
		"no drying in rain"
	)


func test_fire_drying_multiplier() -> void:
	var dry := float(_cfg.dry_gmin)
	check_eq(_t.fire_dry_mult(0.0), 1.0, "no fire: 1")
	check_near(_t.fire_dry_mult(dry / 4.0), 4.0, 1e-6, "four times faster")
	check_eq(_t.fire_dry_mult(dry * 2.0), 1.0, "a slow fire never slows drying")


func test_water_soaks_or_sets_a_floor() -> void:
	var wade := float(_cfg.wade_wet)
	var boots := float(_cfg.wade_wet_boots)
	check_near(_t.wetness_in_water(0.0, true, false, false), float(_cfg.swim_wet), 1e-6, "swimming")
	check_near(_t.wetness_in_water(0.0, false, true, false), wade, 1e-6, "wading")
	check_near(_t.wetness_in_water(0.0, false, true, true), boots, 1e-6, "wading in boots")
	check_near(_t.wetness_in_water(0.9, false, true, false), 0.9, 1e-6, "a floor, never lower")
	check_near(_t.wetness_in_water(0.3, false, false, false), 0.3, 1e-6, "dry land: unchanged")


func test_weather_offset_blends_day_and_night() -> void:
	var peak := float(_cfg.peak_hour)
	check_near(_t.weather_offset_c(peak, -4.0, -2.0), -4.0, 1e-6, "day value at the warmest hour")
	check_near(_t.weather_offset_c(peak + 12.0, -4.0, -2.0), -2.0, 1e-6, "night value 12 h later")
	check_near(_t.weather_offset_c(peak + 6.0, -4.0, -2.0), -3.0, 1e-6, "mean halfway")
	check_near(_t.weather_offset_c(peak - 6.0, -4.0, -2.0), -3.0, 1e-6, "mean on the other side")
