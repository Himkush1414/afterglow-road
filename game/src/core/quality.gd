class_name Quality
extends RefCounted
## Quality presets (23 §3) from the "quality" tuning group. `apply` sets the
## settings the engine owns on a viewport and keeps every preset value
## readable through `value(key)` for the systems that own the rest.
## The player's video settings override the preset's render scale and
## frame cap (Settings conventions: render_scale 0 and max_fps -1 = preset).

const SCALING := {
	"bilinear": Viewport.SCALING_3D_MODE_BILINEAR,
	"none": Viewport.SCALING_3D_MODE_BILINEAR,
	"fsr": Viewport.SCALING_3D_MODE_FSR,
	"fsr2": Viewport.SCALING_3D_MODE_FSR2,
}

## How edges are smoothed: [samples per pixel, pass over the finished picture].
## "taa" smooths over time, but with it the engine builds a second, larger set
## of shaders: 1.3 GB more memory on a desktop card and twice the loading time.
const SMOOTHING := {
	"fxaa": [Viewport.MSAA_DISABLED, Viewport.SCREEN_SPACE_AA_FXAA],
	"smaa": [Viewport.MSAA_DISABLED, Viewport.SCREEN_SPACE_AA_SMAA],
	"msaa2_fxaa": [Viewport.MSAA_2X, Viewport.SCREEN_SPACE_AA_FXAA],
	"msaa2_smaa": [Viewport.MSAA_2X, Viewport.SCREEN_SPACE_AA_SMAA],
	"msaa4_smaa": [Viewport.MSAA_4X, Viewport.SCREEN_SPACE_AA_SMAA],
	"taa": [Viewport.MSAA_DISABLED, Viewport.SCREEN_SPACE_AA_DISABLED],
}

## Values of the applied preset with the player's overrides.
static var current: Dictionary = {}
static var preset_id := ""


static func presets() -> Dictionary:
	return ContentDB.tuning("quality").get("presets", {})


## The player's preset, else the platform default from data.
static func chosen() -> String:
	var p: String = Settings.get_value("video", "preset")
	if presets().has(p):
		return p
	var key := "default_mobile" if OS.has_feature("mobile") else "default_desktop"
	# shortcut: platform default only; the GPU-name and benchmark choice of 23 §1 comes later.
	return ContentDB.tuning("quality").get(key, "")


## Applies `preset` to `viewport` and the engine. False for an unknown preset.
static func apply(preset: String, viewport: Viewport) -> bool:
	if not presets().has(preset):
		Log.error("quality", "unknown preset '%s'" % preset)
		return false
	var v: Dictionary = (presets()[preset] as Dictionary).duplicate(true)
	var scale: float = Settings.get_value("video", "render_scale")
	if scale > 0.0:
		v.render_scale = scale
	var fps: int = Settings.get_value("video", "max_fps")
	if fps >= 0:
		v.frame_cap = fps
	viewport.scaling_3d_scale = v.render_scale
	viewport.mesh_lod_threshold = float(v.get("mesh_lod_px", 1.0))
	viewport.scaling_3d_mode = SCALING[v.scaling_filter]
	viewport.use_taa = v.aa == "taa"
	viewport.msaa_3d = SMOOTHING[v.aa][0]
	viewport.screen_space_aa = SMOOTHING[v.aa][1]
	Engine.max_fps = int(v.frame_cap)
	var vsync: bool = Settings.get_value("video", "vsync")
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)
	RenderingServer.directional_shadow_atlas_set_size(int(v.shadow_map), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_filter(v))
	current = v
	preset_id = preset
	Log.info("quality", "preset %s" % preset)
	return true


## How soft the sun's shadow edges are filtered in preset `v` (0 hard to 5
## softest); the engine's default without a "shadow_filter".
static func shadow_filter(v: Dictionary) -> RenderingServer.ShadowQuality:
	var q := int(v.get("shadow_filter", RenderingServer.SHADOW_QUALITY_SOFT_LOW))
	return clampi(q, 0, RenderingServer.SHADOW_QUALITY_MAX - 1) as RenderingServer.ShadowQuality


## Value of `key` in the applied preset, or null before any apply.
static func value(key: String) -> Variant:
	return current.get(key)
