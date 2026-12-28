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
	vec2 tilt = vec2(0.0);
	if (pool) {
		float r = length(UV);
		float turn = atan(UV.y, UV.x);
		float n = strands(vec2(turn * 3.0, r * 1.6 - TIME * 0.9)) * 0.6 + strands(UV * 1.7 + TIME * 0.12) * 0.4;
		float near = 1.0 - smoothstep(0.25, 1.0, r / radius);
		thick = smoothstep(0.62, 0.30, n - near * 0.45 + 0.12) * near;
		white = 1.0;
	} else {
		// It runs ever faster, so the strands draw out on the way down. Long
		// threads over broad tongues, torn open more and more towards the foot.
		float down = UV.y / (1.0 + COLOR.g * 1.4);
		float run = TIME * speed;
		float fine = value(vec2(UV.x * 13.0, down * 0.9 - run * 0.34));
		float hair = value(vec2(UV.x * 31.0 + fine * 0.8, down * 0.5 - run * 0.38));
		float n = strands(vec2(UV.x * 3.4 + fine * 0.35, down * 0.5 - run * 0.30));
		float wide = value(vec2(UV.x * 0.9 + 3.0, down * 0.12 - run * 0.07));
		float thread = n * 0.45 + fine * 0.25 + hair * 0.2 + wide * 0.25;
		white = smoothstep(0.42, 0.82, thread + COLOR.g * 0.10);
		// clear tongues of water at the crest
		white *= smoothstep(0.0, 0.3, COLOR.g + n * 0.15 - 0.03);
		float side = smoothstep(0.02, 0.42, COLOR.r + (n - 0.55) * 0.55 + (fine - 0.5) * 0.25);
		float gap = smoothstep(0.30, 0.52, thread);
		thick = side * mix(0.30, 0.92, white) * mix(1.0, gap, 0.35 + 0.65 * COLOR.g);
		thick *= smoothstep(0.0, 0.05, COLOR.g);  // it leaves the stream unseen
		tilt = vec2(fine - 0.5, hair - 0.5);
	}
	ALBEDO = mix(water, foam, pool ? 0.85 : white * 0.85);
	NORMAL = normalize(NORMAL + vec3(tilt * 0.9, 0.0));
	ROUGHNESS = mix(0.12, 0.8, white);
	SPECULAR = 0.4;
	BACKLIGHT = foam * 0.25;
	ALPHA = clamp(thick, 0.0, 1.0);
}
