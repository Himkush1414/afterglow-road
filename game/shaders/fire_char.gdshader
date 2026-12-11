shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;
// Char overlay for fuel burning in a fire (09 §8), drawn over the piece's
// own material: it blackens the piece as char_amount (0..1) rises and opens
// glowing cracks along the ridge lines of a noise texture, sampled at the
// model-space position (item meshes need no UVs).

uniform sampler2D noise : repeat_enable, filter_linear;
uniform vec3 crack_colour = vec3(1.0, 0.35, 0.08);
uniform float glow = 3.0;
instance uniform float char_amount = 0.0;
uniform float crack_scale = 6.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 p = vec2(local_pos.y + local_pos.x * 0.5, local_pos.z + local_pos.x * 0.5);
	float n = texture(noise, p * crack_scale).r;
	float ridge = 1.0 - smoothstep(0.0, 0.035, abs(n - 0.5));
	float cracks = ridge * smoothstep(0.2, 0.6, char_amount);
	ALBEDO = mix(vec3(0.02), crack_colour * glow, cracks);
	// Blending happens in linear light: reach full char by 0.6 so it reads black.
	ALPHA = max(smoothstep(0.0, 0.6, char_amount), cracks);
}
