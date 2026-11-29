shader_type spatial;
// Focus highlight on phones (12 §2): an additive brightness pulse drawn as
// an overlay on the focused object's meshes.
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

uniform float peak = 0.125;
uniform float period_s = 1.0;

void fragment() {
	float pulse = 0.5 - 0.5 * cos(TIME * TAU / period_s);
	ALBEDO = vec3(peak * pulse);
}
