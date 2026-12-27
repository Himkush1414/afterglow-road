shader_type spatial;
render_mode cull_disabled;
// A fish seen in a pond. UV.x: 0 at the nose to 1 at the end of the tail;
// UV.y: 0 body, 1 fin. INSTANCE_CUSTOM: r seed of the pattern, g which coat,
// b how fast it swims (1: cruising), a phase of the stroke.

const int COATS = 6;
// Ground colour, patches and small dark marks of each coat.
uniform vec3 coat_ground[COATS] : source_color;
uniform vec3 coat_patch[COATS] : source_color;
uniform vec3 coat_mark[COATS] : source_color;
// Share of the body under patches and marks.
uniform vec2 coat_share[COATS];
uniform float strokes_per_s = 0.8;
uniform float sway = 0.075;

varying vec3 v_body;
varying flat float v_seed;
varying flat int v_coat;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float soft_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 near = vec4(hash(i), hash(i + vec3(1, 0, 0)), hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)));
	vec4 far = vec4(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)));
	vec4 m = mix(near, far, f.z);
	return mix(mix(m.x, m.y, f.x), mix(m.z, m.w, f.x), f.y);
}

void vertex() {
	v_body = VERTEX;
	v_seed = INSTANCE_CUSTOM.r;
	v_coat = clamp(int(INSTANCE_CUSTOM.g * float(COATS)), 0, COATS - 1);
	float along = UV.x;
	float beat = TIME * strokes_per_s * TAU + INSTANCE_CUSTOM.a * TAU - along * 4.2;
	float reach = sway * (0.12 + along * along * 1.6) * (0.35 + 0.65 * INSTANCE_CUSTOM.b);
	VERTEX.x += sin(beat) * reach;
	NORMAL = normalize(NORMAL + vec3(0.0, 0.0, -cos(beat) * reach * 4.2 * NORMAL.x));
	if (UV.y > 0.5 && along < 0.5) {  // the side fins row slowly
		VERTEX.y += sin(TIME * 1.9 + INSTANCE_CUSTOM.a * TAU) * abs(v_body.x) * 0.25;
	}
}

void fragment() {
	vec3 p = v_body * vec3(5.0, 4.0, 4.6) + v_seed * 91.0;
	float patches = soft_noise(p) * 0.7 + soft_noise(p * 2.3 + 7.0) * 0.3;
	float marks = soft_noise(p * 2.1 + 31.0);
	vec2 share = coat_share[v_coat];
	vec3 c = coat_ground[v_coat];
	c = mix(c, coat_patch[v_coat], smoothstep(-0.02, 0.02, patches - 0.75 + 0.5 * share.x));
	c = mix(c, coat_mark[v_coat], smoothstep(-0.02, 0.02, marks - 0.95 + 0.5 * share.y));
	float under = smoothstep(0.0, -0.07, v_body.y);
	c = mix(c, vec3(0.93, 0.88, 0.8), under * 0.6);
	float eye = length(vec2(UV.x - 0.105, (v_body.y - 0.012) * 1.0));
	c = mix(c, vec3(0.015), (1.0 - smoothstep(0.009, 0.013, eye)) * step(UV.y, 0.5));
	float fin = step(0.5, UV.y);
	ALBEDO = mix(c, mix(c, vec3(0.95, 0.9, 0.84), 0.45), fin);
	BACKLIGHT = ALBEDO * 0.4 * fin;
	ROUGHNESS = mix(0.32, 0.6, fin);
	SPECULAR = 0.5;
}
