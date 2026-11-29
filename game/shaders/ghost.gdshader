shader_type spatial;
// Placement ghost (12 §10): an unshaded fresnel hologram, green when the
// pose is valid and red when not.
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

uniform vec3 colour : source_color = vec3(0.3, 1.0, 0.4);
uniform float base_alpha = 0.25;
uniform float rim_alpha = 0.55;

void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = colour;
	ALPHA = clamp(base_alpha + rim_alpha * f, 0.0, 1.0);
}
