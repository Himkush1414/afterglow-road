// The ground colour of fields of flowers, near (terrain) and far (outer ring).
// The numbers come from FlowerDrifts.shader_sets.

uniform sampler2D ground_noise : filter_linear_mipmap, repeat_enable;

// Two sets of flowers, each with a biome of its own and 12 kinds.
uniform ivec2 drift_biome = ivec2(-1);
uniform vec4 drift_kinds[24];
uniform ivec2 drift_count = ivec2(0);
uniform vec2 drift_size_m = vec2(400.0);
uniform vec2 drift_mix = vec2(0.1);
uniform vec2 drift_share = vec2(0.0);
// How much of their share is left in the far distance.
uniform vec2 drift_far = vec2(0.3);
// About this share of the land is plain meadow between the flowers.
uniform vec2 drift_open = vec2(0.0);

// How much of the flowers grows at `map`: as FlowerDrifts.grown.
float drift_grown(int set, vec2 map) {
	float open = drift_open[set];
	if (open <= 0.0) {
		return 1.0;
	}
	float broad = texture(ground_noise, map / (drift_size_m[set] * 0.71) + vec2(0.31, 0.0)).g;
	float rough = texture(ground_noise, map / (drift_size_m[set] * 0.13) + vec2(0.0, 0.17)).r;
	return smoothstep(open - 0.09, open + 0.09, mix(broad, rough, 0.3));
}

// The flowers that grow at `map`: as FlowerDrifts.at, mixed at the borders.
// `pick` (0..1): which of the kinds in reach this spot shows.
vec3 drift_colour(int set, vec2 map, float dist, float pick) {
	// far patches run a little into each other; all of them together would be brown
	float stray = drift_mix[set] + min(dist * 0.0002, 0.12);
	float v = texture(ground_noise, map / drift_size_m[set]).r;
	v = fract(v + 0.22 * texture(ground_noise, map / (drift_size_m[set] * 0.37)).g);
	v += (pick - 0.5) * stray;
	stray *= 0.35;
	vec4 sum = vec4(0.0);
	float low = 0.0;
	for (int i = set * 12; i < set * 12 + drift_count[set]; i++) {
		float high = drift_kinds[i].a;
		float in_reach = max(min(v + stray * 0.5, high) - max(v - stray * 0.5, low), 0.0);
		sum += vec4(drift_kinds[i].rgb, 1.0) * in_reach;
		low = high;
	}
	vec3 c = sum.rgb / max(sum.a, 0.0001);
	// seen from the side the flowers shade each other, and light passes through them
	return max(mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, 1.35), vec3(0.0)) * 0.62;
}
