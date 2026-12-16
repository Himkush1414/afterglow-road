class_name FireGround
extends Node3D
## The ground under one fire (09 §8): a warm glow decal whose radius and
## emission follow the heat level (glow_m[level], glow_energy[level],
## glow_colour; hidden where either is 0), a scorch decal of radius scorch_m
## that stays once shown (scorch_decal, also used for other scorch marks),
## and an ash bed disc of radius ash_m switched by the owner. Textures
## and the ash material are shared by all fires. The
## decals skip FX_LAYER (flame, haze, particles) and PIECE_LAYER (the fuel
## pieces, which fire lights skip too), so they mark only the ground (and
## the ash).
## Numbers: the "fire_fx" tuning group.

const KEYS: Array[String] = ["glow_m", "glow_energy", "glow_colour", "scorch_m", "ash_m"]
## Render layer of the fire's flame, haze and particles; decals skip it.
const FX_LAYER := 4
## Render layer of the fuel pieces; decals and fire lights skip it.
const PIECE_LAYER := 5
## All 20 render layers.
const ALL_LAYERS := 0xFFFFF
## Decal box height: projects from this far above down to as far below.
const DEPTH_M := 1.0
const ASH_H := 0.03
const ASH_COLOUR := Color(0.32, 0.31, 0.3)
const SCORCH_COLOUR := Color(0.05, 0.04, 0.035, 0.85)

## Glow textures by colour (one per fire colour, shared).
static var _glow_texs := {}
static var _mark_tex: GradientTexture2D
static var _ash_mesh: CylinderMesh

var glow: Decal
var scorch: Decal
var ash: MeshInstance3D
## Heat level shown; -1 before the first show_level().
var level := -1

var _cfg := {}


## Uses the "fire_fx" tuning group; false when keys are missing.
func setup(cfg: Dictionary) -> bool:
	for key in KEYS:
		if not cfg.has(key):
			return false
	_cfg = cfg
	glow = Decal.new()
	glow.texture_emission = _radial(Color.from_string(str(cfg.glow_colour), Color.ORANGE))
	glow.cull_mask = ALL_LAYERS & ~(fx_layer_mask() | piece_layer_mask())
	add_child(glow)
	scorch = scorch_decal(float(cfg.scorch_m))
	scorch.visible = false
	add_child(scorch)
	ash = MeshInstance3D.new()
	ash.mesh = _shared_ash()
	ash.scale = Vector3(float(cfg.ash_m), 1.0, float(cfg.ash_m))
	ash.position.y = ASH_H * 0.5
	ash.visible = false
	add_child(ash)
	show_level(0)
	return true


## A scorch mark of radius `r` metres: the shared mark texture in the
## scorch colour, projected down onto the ground (not the fire's layers).
static func scorch_decal(r: float) -> Decal:
	var d := Decal.new()
	d.texture_albedo = _radial()
	d.modulate = SCORCH_COLOUR
	d.cull_mask = ALL_LAYERS & ~(fx_layer_mask() | piece_layer_mask())
	d.size = Vector3(2.0 * r, 2.0 * DEPTH_M, 2.0 * r)
	return d


## Layer mask of FX_LAYER.
static func fx_layer_mask() -> int:
	return 1 << (FX_LAYER - 1)


## Layer mask of PIECE_LAYER.
static func piece_layer_mask() -> int:
	return 1 << (PIECE_LAYER - 1)


## Puts every mesh and particle system in `root` (itself included) on the
## layers of `mask` only (default: FX_LAYER).
static func to_fx_layer(root: Node, mask := 0) -> void:
	var m := mask if mask != 0 else fx_layer_mask()
	if root is VisualInstance3D:
		(root as VisualInstance3D).layers = m
	for n in root.find_children("*", "VisualInstance3D", true, false):
		(n as VisualInstance3D).layers = m


## Shows heat level `lv` (clamped to the tables) in the glow.
func show_level(lv: int) -> void:
	level = lv
	var radii: Array = _cfg.glow_m
	var energies: Array = _cfg.glow_energy
	var r := float(radii[clampi(lv, 0, radii.size() - 1)])
	glow.emission_energy = float(energies[clampi(lv, 0, energies.size() - 1)])
	glow.size = Vector3(2.0 * r, 2.0 * DEPTH_M, 2.0 * r)
	glow.visible = r > 0.0 and glow.emission_energy > 0.0


## Shows the scorch mark; it stays (09 §8: permanent).
func mark_scorched() -> void:
	scorch.visible = true


## Shows or hides the ash bed.
func show_ash(on: bool) -> void:
	ash.visible = on


## Radial textures shared by all fires. With an `emission` colour: that
## colour fading to black (decal emission adds its colour, so black adds
## nothing; the colour is baked in because the Mobile renderer does not tint
## decal emission by `modulate`; one texture per colour). Without:
## a white mask whose alpha fades to 0 at the rim.
static func _radial(emission := Color.TRANSPARENT) -> GradientTexture2D:
	var glow := emission.a > 0.0
	var have: GradientTexture2D = _glow_texs.get(emission) if glow else _mark_tex
	if have != null:
		return have
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.gradient = Gradient.new()
	if glow:
		tex.gradient.offsets = PackedFloat32Array([0.0, 1.0])
		tex.gradient.colors = PackedColorArray([emission, Color.BLACK])
		_glow_texs[emission] = tex
	else:
		tex.gradient.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
		tex.gradient.colors = PackedColorArray(
			[Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.8), Color(1.0, 1.0, 1.0, 0.0)]
		)
		_mark_tex = tex
	return tex


## A unit-radius flat disc in ash grey, shared by all fires.
static func _shared_ash() -> CylinderMesh:
	if _ash_mesh != null:
		return _ash_mesh
	_ash_mesh = CylinderMesh.new()
	_ash_mesh.top_radius = 1.0
	_ash_mesh.bottom_radius = 1.0
	_ash_mesh.height = ASH_H
	_ash_mesh.radial_segments = 16
	_ash_mesh.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ASH_COLOUR
	mat.roughness = 1.0
	_ash_mesh.material = mat
	return _ash_mesh
