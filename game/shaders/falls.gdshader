shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled, diffuse_lambert_wrap, specular_schlick_ggx;
// Falling water, and with `pool` the foam where it lands. UV: metres across
// and along (pool: metres from the middle). COLOR.r: 0 at the sides, 1 in the
// middle; COLOR.g: how far down, 0 at the crest, 1 at the foot.

uniform bool pool = false;
uniform vec3 water : source_color = vec3(0.32, 0.52, 0.56);
uniform vec3 foam : source_color = vec3(0.93, 0.97, 1.0);
// Metres a second at the foot of the fall.
uniform float speed = 5.0;
uniform float radius = 3.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float value(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float strands(vec2 p) {
	return value(p) * 0.6 + value(p * vec2(2.3, 1.7) + 7.1) * 0.4;
}

void fragment() {
	float white;
	float thick;
	if (pool) {
		float r = length(UV);
		float turn = atan(UV.y, UV.x);
		float n = strands(vec2(turn * 3.0, r * 1.6 - TIME * 0.9)) * 0.6 + strands(UV * 1.7 + TIME * 0.12) * 0.4;
		float near = 1.0 - smoothstep(0.25, 1.0, r / radius);
		thick = smoothstep(0.62, 0.30, n - near * 0.45 + 0.12) * near;
		white = 1.0;
	} else {
		// it runs ever faster, so the strands draw out on the way down
		float down = UV.y / (1.0 + COLOR.g * 1.4);
		float n = strands(vec2(UV.x * 3.4, down * 0.9 - TIME * speed * 0.55));
		float wide = value(vec2(UV.x * 0.9, down * 0.25 - TIME * speed * 0.18));
		white = smoothstep(0.30, 0.72, n * 0.7 + wide * 0.35 + COLOR.g * 0.22);
		float side = smoothstep(0.0, 0.35 + n * 0.45, COLOR.r);
		thick = side * mix(0.62, 0.95, white) * smoothstep(0.0, 0.10, COLOR.g + 0.04);
	}
	ALBEDO = mix(water, foam, white);
	ROUGHNESS = mix(0.12, 0.8, white);
	SPECULAR = 0.4;
	BACKLIGHT = foam * 0.35;
	ALPHA = clamp(thick, 0.0, 1.0);
}
