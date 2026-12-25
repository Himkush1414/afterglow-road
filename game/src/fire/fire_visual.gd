class_name FireVisual
extends Node3D
## The look of one fire (09 §8): builds the flame, light, embers, smoke,
## ground marks, haze, steam and fuel pieces from the "fire_fx" tuning group
## and keeps them in step with the bound FireSource each frame, and with the
## weather on it (set_weather). The heat level drives every part; while rain
## falls on a lit fire the flame, light and haze show one level lower. While
## the fire ignites, the flame grows to the level-2 height over the tinder's
## burn time. The pieces are the tinder, kindling and fuel with their shares
## left; added kindling or fuel fires the ember burst. The scorch mark shows
## once the fire has burned (kept by this node), the ash bed while embers or
## out after a burn. The fire's own meshes sit on FireGround.FX_LAYER and
## PIECE_LAYER, so the ground decals mark only the ground; the fire light
## skips both: the pieces it sits inside (they would glare; burning wood
## reads dark with glowing cracks) and its own smoke and steam (they would
## read as orange balls, and lit particles cost fill rate on phones).

## Fires whose light casts shadows on desktop: each costs 0.5 to 0.8 ms at 1080p.
const DESKTOP_SHADOWS := 2

var fire: FireSource
var flame: FireFlame
var light: FireLight
var embers: FireEmbers
var smoke: FireSmoke
var ground: FireGround
var haze: FireHaze
var steam: FireSteam
var pieces: FirePieces
## Heat level shown by the flame, light and haze (after the rain step).
var shown_level := -1
## Rain load on the fire (0..1), from set_weather().
var rain_load := 0.0

var _item_of: Callable
var _burned := false
var _piece_count := -1


## Builds the parts from the "fire_fx" tuning group; `phone`: the phone
## path; `item_of(id) -> ItemDef` gives the pieces; `seed` varies the noise.
## False when any part refuses the tuning.
func setup(cfg: Dictionary, phone: bool, item_of: Callable, seed := 0) -> bool:
	_item_of = item_of
	flame = FireFlame.new()
	light = FireLight.new()
	embers = FireEmbers.new()
	smoke = FireSmoke.new()
	ground = FireGround.new()
	haze = FireHaze.new()
	steam = FireSteam.new()
	pieces = FirePieces.new()
	var ok := (
		flame.setup(cfg, phone, float(seed))
		and light.setup(cfg, seed)
		and embers.setup(cfg, phone)
		and smoke.setup(cfg, phone)
		and ground.setup(cfg)
		and haze.setup(cfg, phone)
		and steam.setup(cfg)
		and pieces.setup(cfg)
	)
	for part: Node3D in [ground, pieces, flame, light, embers, smoke, haze, steam]:
		add_child(part)
	for part: Node3D in [flame, embers, smoke, haze, steam]:
		FireGround.to_fx_layer(part)
	light.light_cull_mask = (
		FireGround.ALL_LAYERS & ~(FireGround.fx_layer_mask() | FireGround.piece_layer_mask())
	)
	return ok


## Follows `f` from now on.
func bind(f: FireSource) -> void:
	fire = f
	_burned = false
	_piece_count = -1
	shown_level = -1
	refresh()


## Flame, smoke, steam and haze rise straight up, whatever the fire lies on.
func rise_upright() -> void:
	for part: Node3D in [flame, smoke, steam, haze]:
		if part != null:
			part.global_basis = Basis.IDENTITY


## The weather on the fire: wind toward `dir` at effective speed `w_eff`
## (m/s) and the rain load (0..1).
func set_weather(dir: Vector3, w_eff: float, load_on_fire: float) -> void:
	rain_load = clampf(load_on_fire, 0.0, 1.0)
	flame.set_wind(dir, w_eff)
	embers.set_wind(dir, w_eff)
	smoke.set_wind(dir, w_eff)


## Brings every part in step with the fire.
func refresh() -> void:
	if fire == null:
		return
	var lit := fire.is_lit()
	var lv := fire.heat_level()
	if lit:
		_burned = true
	var shown := lv - 1 if lit and rain_load > 0.0 and lv >= 2 else lv
	if shown != shown_level:
		shown_level = shown
		light.show_level(shown)
		haze.show_level(shown)
		flame.show_level(shown)
	if fire.state == FireSource.State.IGNITING:
		flame.show_height(flame.height_of(2) * _tinder_burned())
	elif flame.height_m != flame.height_of(shown):
		flame.show_level(shown)
	if embers.level != lv:
		embers.show_level(lv)
		ground.show_level(lv)
	if smoke.level != lv or not is_equal_approx(smoke.wetness, fire.wetness):
		smoke.show_level(lv, fire.wetness)
	steam.show_rain(rain_load, lit)
	if _burned:
		ground.mark_scorched()
	ground.show_ash(
		_burned and (fire.state == FireSource.State.EMBERS or fire.state == FireSource.State.OUT)
	)
	_show_pieces(lit)


func _process(_delta: float) -> void:
	refresh()


## Every part on at its top level, for the pipeline warm-up (no fire bound).
func show_all() -> void:
	set_process(false)
	var top := 1000
	flame.show_level(top)
	light.show_level(top)
	light.shadow_enabled = true
	embers.show_level(top)
	embers.burst()
	smoke.show_level(top, 1.0)
	ground.show_level(top)
	ground.mark_scorched()
	ground.show_ash(true)
	haze.show_level(top)
	steam.show_rain(1.0, true)


## Fire light shadows (02 §2): the DESKTOP_SHADOWS lit fires nearest to `eye`
## cast them, on the phone path only the nearest.
static func pick_shadows(looks: Array, eye: Vector3, phone: bool) -> void:
	var lit := looks.filter(func(v: FireVisual) -> bool: return v.light.visible)
	lit.sort_custom(
		func(a: FireVisual, b: FireVisual) -> bool:
			return (
				a.global_position.distance_squared_to(eye)
				< b.global_position.distance_squared_to(eye)
			)
	)
	var most := 1 if phone else DESKTOP_SHADOWS
	var chosen := lit.slice(0, most)
	for v: FireVisual in looks:
		v.light.shadow_enabled = v in chosen


## Share (0..1) of the tinder burned while igniting.
func _tinder_burned() -> float:
	if fire.tinder.is_empty():
		return 1.0
	var def: ItemDef = _item_of.call(fire.tinder[0])
	if def == null or def.fuel_gmin <= 0.0:
		return 1.0
	return clampf(1.0 - float(fire.tinder[1]) / def.fuel_gmin, 0.0, 1.0)


func _show_pieces(lit: bool) -> void:
	var list: Array = []
	var all: Array = []
	if not fire.tinder.is_empty():
		all.append(fire.tinder)
	all.append_array(fire.kindling)
	all.append_array(fire.fuel)
	for p: Array in all:
		var def: ItemDef = _item_of.call(p[0])
		if def != null:
			var share := float(p[1]) / def.fuel_gmin if def.fuel_gmin > 0.0 else 1.0
			list.append([def, share])
	var count := fire.kindling.size() + fire.fuel.size()
	if lit and _piece_count >= 0 and count > _piece_count:
		embers.burst()
	_piece_count = count
	pieces.show_pieces(list)
