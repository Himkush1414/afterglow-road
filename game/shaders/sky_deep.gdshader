shader_type sky;
render_mode use_half_res_pass;
// The sky of sky.gdshader with cumulus one looks into: DEEP_CLOUDS marches
// through the layer in the half-resolution pass. Not for the mobile
// renderer, whose half-resolution target has no room for the opacity.

#define DEEP_CLOUDS
#include "res://shaders/common/sky_body.gdshaderinc"
