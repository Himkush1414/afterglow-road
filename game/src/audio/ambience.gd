class_name Ambience
extends Node
## The sound of the place and the weather (19 §2.2): wind, trees, grass, rain
## on what is overhead, birds by day and insects by night. Every LOOK_S it
## works out how loud each bed should be (`targets`) and moves there over
## "fade_s". Numbers: the "ambience" object of the "audio" tuning. Optional:
## "night_wind" and "night_insects", what is left of a gentle wind and of the
## insects at night, and "spells" {"gap_s", "share"}: a gentle wind is heard
## only now and then, about every gap_s, for that share of the time.

const KEYS: Array[String] = [
	"fade_s",
	"indoor_from",
	"indoor_share",
	"indoor_hz",
	"needle_biomes",
	"gust_ms",
	"gust_gap_s",
	"thunder_far_m"
]
const BEDS: Array[StringName] = [
	&"wind_low",
	&"wind_mid",
	&"wind_high",
	&"wind_trees_leaf",
	&"wind_trees_needle",
	&"wind_grass",
	&"rain_open_light",
	&"rain_open_heavy",
	&"rain_canopy",
	&"rain_roof_timber",
	&"rain_tent",
	&"amb_birds",
	&"amb_night",
	&"amb_meadow_day"
]
## Kept under a roof at full: the rain on it.
const UNDER_ROOF: Array[StringName] = [&"rain_roof_timber", &"rain_tent"]
const LOOK_S := 0.5
const OPEN_HZ := 20500.0
const BUS := &"Ambience"


## What the beds depend on at one place and time.
class Scene:
	var wind_ms := 0.0
	var exposure := 1.0
	var cover := 0.0  # trees overhead and around, 0..1
	var needles := false
	var grass := 0.0  # 0..1
	var rain := 0.0  # 0..1
	var roof := ""  # Shelter kind, "" in the open
	var enclosure := 0.0
	var time_h := 12.0
	var spell := 1.0  # how much of a gentle wind is heard just now, 0..1


## Callable() -> Scene.
var scene_now: Callable
var levels := {}  # bed -> 0..1 now

var _cfg := {}
var _beds := {}
var _want := {}
var _look_s := 0.0
var _gust_from := 0.0
var _gust_s := 0.0
var _filter: AudioEffectLowPassFilter


func setup(cfg: Dictionary) -> bool:
	if not cfg.has_all(KEYS):
		return false
	_cfg = cfg
	for id in BEDS:
		var bed := Audio.loop(id, self, false)
		if bed != null:
			_beds[id] = bed
			levels[id] = 0.0
	_filter = _bus_filter()
	return true


func _exit_tree() -> void:
	if _filter != null:
		_filter.cutoff_hz = OPEN_HZ


func _process(delta: float) -> void:
	if _cfg.is_empty() or not scene_now.is_valid():
		return
	_look_s -= delta
	_gust_s -= delta
	if _look_s <= 0.0:
		_look_s = LOOK_S
		var s: Scene = scene_now.call()
		s.spell = spell_at(Time.get_ticks_msec() / 1000.0)
		_want = targets(s)
		_gust(s)
	var step := delta / float(_cfg.fade_s)
	for id: StringName in _beds:
		levels[id] = move_toward(levels[id], float(_want.get(id, 0.0)), step)
		Audio.level(_beds[id], levels[id])
	var hz := float(_cfg.indoor_hz) if float(_want.get(&"indoors", 0.0)) > 0.0 else OPEN_HZ
	_filter.cutoff_hz = lerpf(_filter.cutoff_hz, hz, clampf(step * 2.0, 0.0, 1.0))


## How much of a gentle wind is heard at `seconds`: it comes and goes, never
## twice alike, and is gone in between.
func spell_at(seconds: float) -> float:
	var spells: Dictionary = _cfg.get("spells", {})
	if spells.is_empty():
		return 1.0
	var t := TAU * seconds / float(spells.gap_s)
	var wave := 0.5 + 0.35 * sin(t) + 0.15 * sin(t * 0.37 + 1.7)
	var from := 1.0 - float(spells.share)
	return smoothstep(from - 0.12, from + 0.2, wave)


## How loud every bed should be in `s`, 0..1 of its level. "indoors" is 1
## where the walls keep the sound out.
func targets(s: Scene) -> Dictionary:
	var out := {}
	var w := s.wind_ms
	var day := smoothstep(4.5, 6.0, s.time_h) * (1.0 - smoothstep(19.5, 21.0, s.time_h))
	# a gentle wind comes in spells and rests at night, a strong one is heard
	var gentle := s.spell * lerpf(float(_cfg.get("night_wind", 1.0)), 1.0, day)
	var heard := lerpf(gentle, 1.0, smoothstep(6.0, 10.0, w))
	var free := (0.3 + 0.7 * clampf(s.exposure, 0.0, 1.0)) * heard
	out[&"wind_low"] = (
		free * lerpf(0.35, 1.0, smoothstep(0.5, 3.0, w)) * (1.0 - smoothstep(5.0, 9.0, w))
	)
	out[&"wind_mid"] = free * smoothstep(4.0, 7.0, w) * (1.0 - smoothstep(11.0, 15.0, w))
	out[&"wind_high"] = free * smoothstep(10.0, 15.0, w)
	var trees := heard * s.cover * pow(clampf(w / 12.0, 0.0, 1.0), 0.8)
	out[&"wind_trees_needle"] = trees if s.needles else 0.0
	out[&"wind_trees_leaf"] = 0.0 if s.needles else trees
	out[&"wind_grass"] = heard * s.grass * (1.0 - s.cover) * clampf(w / 10.0, 0.0, 1.0)
	var dry := 1.0 - smoothstep(0.02, 0.3, s.rain)
	var calm := 1.0 - 0.7 * smoothstep(4.0, 13.0, w)
	out[&"amb_birds"] = day * dry * calm * lerpf(0.35, 1.0, s.cover) * _early(s.time_h)
	var insects := float(_cfg.get("night_insects", 1.0)) * (0.4 if s.needles else 1.0)
	out[&"amb_night"] = (1.0 - day) * dry * calm * insects
	var warm := smoothstep(8.5, 11.0, s.time_h) * (1.0 - smoothstep(17.0, 19.5, s.time_h))
	out[&"amb_meadow_day"] = warm * dry * calm * s.grass * (1.0 - s.cover)
	_rain(s, out)
	var indoors := s.roof != "" and s.enclosure >= float(_cfg.indoor_from)
	if indoors:
		for id: StringName in out:
			if not id in UNDER_ROOF:
				out[id] *= float(_cfg.indoor_share)
	out[&"indoors"] = float(indoors)
	return out


## Rain falls on a roof, on leaves or on open ground.
func _rain(s: Scene, out: Dictionary) -> void:
	var amount := clampf(s.rain, 0.0, 1.0)
	var heavy := smoothstep(0.3, 0.75, amount)
	var open := 1.0 if s.roof != "" else 1.0 - 0.75 * s.cover
	out[&"rain_open_light"] = open * smoothstep(0.0, 0.15, amount) * (1.0 - 0.6 * heavy)
	out[&"rain_open_heavy"] = open * heavy
	out[&"rain_canopy"] = 0.0 if s.roof != "" else s.cover * sqrt(amount)
	out[&"rain_tent"] = sqrt(amount) if s.roof == "tent" else 0.0
	out[&"rain_roof_timber"] = sqrt(amount) if s.roof != "" and s.roof != "tent" else 0.0


## Birds sing most in the first hours of light.
static func _early(hour: float) -> float:
	return lerpf(1.0, 0.6, smoothstep(7.5, 10.0, hour))


## The thunder of a strike `distance_m` away arrives.
func thunder(distance_m: float) -> void:
	var far := float(_cfg.thunder_far_m)
	var near := distance_m < far * 0.4
	var db := -18.0 * clampf(distance_m / far, 0.0, 1.0)
	Audio.play(
		&"thunder_near" if near else &"thunder_far", Audio.NOWHERE, db + (0.0 if near else 9.0)
	)


## A gust is heard when the wind here rises fast.
func _gust(s: Scene) -> void:
	var rise := s.wind_ms - _gust_from
	_gust_from = lerpf(_gust_from, s.wind_ms, 0.5)
	if rise > float(_cfg.gust_ms) and _gust_s <= 0.0 and s.roof == "":
		_gust_s = float(_cfg.gust_gap_s)
		Audio.play(&"wind_gust", Audio.NOWHERE, lerpf(-8.0, 0.0, clampf(s.exposure, 0.0, 1.0)))


static func _bus_filter() -> AudioEffectLowPassFilter:
	var bus := AudioServer.get_bus_index(BUS)
	for i in AudioServer.get_bus_effect_count(bus):
		var e := AudioServer.get_bus_effect(bus, i)
		if e is AudioEffectLowPassFilter:
			return e
	var made := AudioEffectLowPassFilter.new()
	made.cutoff_hz = OPEN_HZ
	made.resonance = 0.3
	AudioServer.add_bus_effect(bus, made)
	return made
