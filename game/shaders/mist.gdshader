shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Mist without the depth texture (phones).
#include "res://shaders/common/mist.gdshaderinc"
