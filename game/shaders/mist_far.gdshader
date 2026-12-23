shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Clouds on far mountains: they stand in the light before the haze, which
// would otherwise give them the colour of the mountain behind (desktop).
#define SOFT
#include "res://shaders/common/mist.gdshaderinc"
