shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_always, shadows_disabled, fog_disabled;
// A figure made of light: clear in the middle, bright along its outline,
// fading towards the feet, with slow veils drifting up through it.

uniform vec3 light_colour : source_color = vec3(0.8, 0.9, 1.0);
uniform vec3 warm_colour : source_color = vec3(1.0, 0.82, 0.88);
// 0: not there, 1: fully there.
uniform float there = 1.0;
uniform float shine = 2.4;
// Height of the ground it stands on (world).
uniform float ground_y = 0.0;

varying vec3 v_world;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float soft_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 a = vec4(hash(i), hash(i + vec3(1, 0, 0)), hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)));
	vec4 b = vec4(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)));
	vec4 m = mix(a, b, f.z);
	return mix(mix(m.x, m.y, f.x), mix(m.z, m.w, f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float up = v_world.y - ground_y;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float veil = soft_noise(vec3(v_world.xz * 5.0, v_world.y * 3.0 - TIME * 0.45).xzy);
	float body = 0.42 + 0.26 * veil + 0.7 * rim;
	// it comes and goes from the ground up, with a ragged edge
	float edge = there * 2.6 - 0.3;
	float shown = smoothstep(edge, edge - 0.35, up + (veil - 0.5) * 0.5);
	ALBEDO = mix(light_colour, warm_colour, clamp(up * 0.4 + veil * 0.4, 0.0, 1.0)) * (0.85 + shine * rim);
	ALPHA = clamp(body * shown * smoothstep(0.0, 0.55, up), 0.0, 1.0);
}
