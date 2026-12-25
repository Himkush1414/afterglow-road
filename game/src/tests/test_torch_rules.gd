extends TestCase
## Torch rules (09 §2, §3.1) with made-up numbers: lighting one torch,
## burning to the end, going out after being wet long enough, relighting.

const CFG := {
	"item": "brand",
	"burn_gmin": 50.0,
	"out_gmin": 3.0,
	"rain_above": 0.4,
	"level": 2,
	"ground_reach_m": 0.5
}

var _rules := TorchRules.new()
var _brand := ItemDef.new()
var _stick := ItemDef.new()


func before_each() -> void:
	_rules = TorchRules.new()
	check(_rules.setup(CFG), ", ".join(_rules.errors))
	_brand.id = &"brand"
	_brand.stack = 5
	_stick.id = &"stick"


func test_setup_needs_its_keys() -> void:
	var r := TorchRules.new()
	check(not r.setup({"item": "brand"}), "missing keys refused")
	check_eq(r.errors.size(), 5, "one error per missing key")
	check(not r.is_torch(_brand), "no torch before setup")
	var content := TorchRules.new()
	var cfg: Dictionary = ContentDB.tuning("fire").get("torch", {})
	check(content.setup(cfg), "the content's torch: " + ", ".join(content.errors))


func test_lights_one_torch_that_burns_to_its_end() -> void:
	var s := ItemStack.of(_brand, 1)
	check(not TorchRules.is_lit(s, 0.0), "unlit at first")
	check(not _rules.light(ItemStack.of(_stick, 1), 10.0), "only the torch item")
	check(not _rules.light(ItemStack.of(_brand, 2), 10.0), "one torch at a time")
	check(_rules.light(s, 10.0), "lit")
	check_near(s.lit_until, 60.0, 1e-6, "burns its minutes")
	check(not _rules.light(s, 20.0), "not while it burns")
	check(TorchRules.is_lit(s, 59.9) and not TorchRules.burnt_out(s, 59.9), "burning at 59.9")
	check(TorchRules.burnt_out(s, 60.0) and not TorchRules.is_lit(s, 60.0), "used up at 60")
	check(not TorchRules.burnt_out(ItemStack.of(_brand, 1), 99.0), "an unlit torch is not used up")


func test_wet_long_enough_puts_it_out_and_it_lights_again() -> void:
	var s := ItemStack.of(_brand, 1)
	_rules.light(s, 0.0)
	check(not _rules.tick_wet(s, 2.0, 2.0, true, 0.0), "swimming 2 minutes: still lit")
	check(not _rules.tick_wet(s, 1.0, 3.0, false, 0.4), "rain at the limit is dry: count reset")
	check_eq(_rules.wet_gmin, 0.0, "reset")
	check(not _rules.tick_wet(s, 2.0, 5.0, false, 0.5), "heavy rain 2 minutes")
	check(_rules.tick_wet(s, 1.0, 6.0, false, 0.5), "3 minutes wet: out")
	check(not TorchRules.is_lit(s, 6.0) and not TorchRules.burnt_out(s, 6.0), "out, not used up")
	check(not _rules.tick_wet(s, 5.0, 11.0, true, 1.0), "an unlit torch does not go out again")
	check(_rules.light(s, 11.0), "lit again")
	check_near(s.lit_until, 61.0, 1e-6, "for a full burn")


func _lamp_rules() -> TorchRules:
	var cfg := CFG.duplicate()
	cfg.lamps = {"lamp": {"fuel_item": "oil", "rain_above": 9.0, "level": 1}}
	var r := TorchRules.new()
	check(r.setup(cfg), ", ".join(r.errors))
	return r


func _lamp() -> ItemStack:
	var d := ItemDef.new()
	d.id = &"lamp"
	d.tool = ItemDef.Tool.new()
	d.tool.durability = 100
	return ItemStack.of(d)


func test_a_lamp_burns_its_fuel_and_keeps_what_is_left() -> void:
	var r := _lamp_rules()
	var s := _lamp()
	check(r.is_torch(s.def) and r.fuel_of(s.def) == "oil", "a lamp is a light with fuel")
	check_eq(r.fuel_of(_brand), "", "a torch takes none")
	check(r.light(s, 10.0), "lit")
	check_near(s.lit_until, 110.0, 1e-6, "as long as its fuel lasts")
	r.burn_down(s, 40.0)
	check_eq(s.dur, 70, "30 minutes burned")
	r.put_out(s, 50.0)
	check(not TorchRules.is_lit(s, 50.0) and s.dur == 60, "out, with 60 left")
	check(r.light(s, 500.0), "lit again much later")
	check_near(s.lit_until, 560.0, 1e-6, "for what was left")
	r.put_out(s, 560.0)
	check(not r.light(s, 600.0), "empty: it does not light")
	TorchRules.fill(s)
	check(r.light(s, 600.0) and s.lit_until > 699.0, "filled: it does")


func test_rain_puts_out_a_torch_but_not_a_lamp() -> void:
	var r := _lamp_rules()
	var s := _lamp()
	r.light(s, 0.0)
	check(not r.tick_wet(s, 10.0, 10.0, false, 1.0), "rain does not reach the wick")
	check(r.tick_wet(s, 10.0, 20.0, true, 0.0), "water does")
	check_eq(s.dur, 80, "it keeps its fuel")
