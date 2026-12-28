shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;
// The land as a small relief (ReliefMap): a flat mesh round the origin takes
// its height and colours from the world's own textures around `focus`, with
// light from the north-west as on printed maps. Round, with a soft rim.

uniform sampler2D ground_tex : filter_nearest, repeat_disable;
uniform sampler2D macro_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D water_levels : filter_nearest, repeat_disable;
uniform bool use_levels = false;
uniform float size_m = 8192.0;
uniform float sample_m = 2.0;
uniform float height_scale = 0.02;
uniform float height_offset = 0.0;
uniform float sea_level = 0.0;
// Map position in the middle (x, z) and the height that lies at y = 0.
uniform vec3 focus = vec3(0.0);
uniform float radius_m = 300.0;
uniform float exaggerate = 1.5;
uniform vec3 deep_water : source_color = vec3(0.09, 0.27, 0.42);
uniform vec3 shallow_water : source_color = vec3(0.30, 0.58, 0.68);

varying vec2 v_map;
varying vec2 v_flat;

float texel(ivec2 t) {
	ivec2 last = textureSize(ground_tex, 0) - ivec2(1);
	vec2 rg = texelFetch(ground_tex, clamp(t, ivec2(0), last), 0).rg;
	return (rg.r * 255.0 + rg.g * 255.0 * 256.0) * height_scale - height_offset;
}

float ground(vec2 map) {
	vec2 idx = map / sample_m;
	ivec2 i = ivec2(floor(idx));
	vec2 f = idx - vec2(i);
	return mix(mix(texel(i), texel(i + ivec2(1, 0)), f.x),
			mix(texel(i + ivec2(0, 1)), texel(i + ivec2(1, 1)), f.x), f.y);
}

// Water level near `map`, or far below everything.
float level_at(vec2 map) {
	if (!use_levels) {
		return sea_level;
	}
	vec2 idx = map / size_m * vec2(textureSize(water_levels, 0)) - 0.5;
	ivec2 i = ivec2(floor(idx));
	vec2 f = idx - vec2(i);
	float sum = 0.0;
	float share = 0.0;
	for (int k = 0; k < 4; k++) {
		ivec2 o = ivec2(k & 1, k >> 1);
		vec2 rg = texelFetch(water_levels, max(i + o, ivec2(0)), 0).rg;
		float code = rg.r * 255.0 + rg.g * 255.0 * 256.0;
		if (code > 0.5) {
			float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y) + 1e-5;
			sum += code * w;
			share += w;
		}
	}
	return max(share > 0.0 ? sum / share * height_scale - height_offset : -1e4, sea_level);
}

void vertex() {
	v_flat = VERTEX.xz;
	v_map = focus.xy + VERTEX.xz;
	VERTEX.y = (max(ground(v_map), level_at(v_map)) - focus.z) * exaggerate;
}

void fragment() {
	float step_m = max(sample_m, radius_m / 220.0);
	float here = ground(v_map);
	vec3 n = normalize(vec3(ground(v_map - vec2(step_m, 0.0)) - ground(v_map + vec2(step_m, 0.0)),
			2.0 * step_m / exaggerate, ground(v_map - vec2(0.0, step_m)) - ground(v_map + vec2(0.0, step_m))));
	float light = 0.42 + 0.75 * clamp(dot(n, normalize(vec3(-0.55, 0.75, -0.45))), 0.0, 1.0);
	vec3 c = texture(macro_tex, v_map / size_m).rgb;
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(vec3(grey), c, 1.08) * 1.65 * light;
	float depth = level_at(v_map) - here;
	vec3 water = mix(shallow_water, deep_water, smoothstep(0.0, 5.0, depth));
	float shore = smoothstep(-0.25, 0.1, depth);
	c = mix(c, water, shore);
	// a pale line where water meets land
	c += vec3(0.25) * shore * (1.0 - smoothstep(0.1, 0.7, depth));
	float r = length(v_flat) / radius_m;
	if (r > 1.0 || any(lessThan(v_map, vec2(0.0))) || any(greaterThan(v_map, vec2(size_m)))) {
		discard;
	}
	ALBEDO = c * (1.0 - 0.35 * smoothstep(0.86, 1.0, r));
}
