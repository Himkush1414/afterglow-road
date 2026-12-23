shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Mist that fades where it meets the scene (desktop).
#define SOFT
#include "res://shaders/common/mist.gdshaderinc"
