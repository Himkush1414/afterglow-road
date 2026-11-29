shader_type spatial;
// Focus outline on desktop (12 §2): an additive fresnel rim drawn as an
// overlay on the focused object's meshes.
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

uniform vec3 rim_colour : source_color = vec3(1.0, 0.95, 0.85);
uniform float strength = 0.6;
uniform float power = 3.0;

void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), power);
	ALBEDO = rim_colour * f * strength;
}
