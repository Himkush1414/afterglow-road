shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Flame card (09 §8): a unit quad whose base sits at the origin, sized by
// flame_height and width_ratio. Two scrolling noise layers erode the alpha;
// colour ramp from a white-yellow core through orange to deep red tips; HDR
// emission. The top leans downwind by `lean` (radians) toward `wind_dir`
// (world space, unit), the base stays put.

uniform sampler2D noise_a : repeat_enable, filter_linear;
uniform sampler2D noise_b : repeat_enable, filter_linear;
uniform float intensity = 6.0;
uniform float width_ratio = 0.7;
instance uniform float flame_height = 0.7;
instance uniform float lean = 0.0;
instance uniform vec3 wind_dir = vec3(1.0, 0.0, 0.0);
instance uniform float seed = 0.0;
// Share of the intensity, and how much the foot is drawn in (0: as wide as
// the flame, for a fire on the ground; 1: round, for the head of a torch).
instance uniform float gain = 1.0;
instance uniform float round_foot = 0.0;

void vertex() {
	VERTEX.x *= flame_height * width_ratio;
	VERTEX.y *= flame_height;
	vec3 local_wind = inverse(mat3(MODEL_MATRIX)) * wind_dir;
	VERTEX += local_wind * tan(lean) * VERTEX.y;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	float n1 = texture(noise_a, uv * vec2(1.0, 0.6) + vec2(seed, t * 1.3)).r;
	float n2 = texture(noise_b, uv * vec2(1.7, 1.1) + vec2(seed * 2.0, t * 2.1)).r;
	float half_width = 0.5 * mix(1.0, sqrt(clamp((1.0 - uv.y) * 2.6, 0.0, 1.0)), round_foot);
	float body = smoothstep(0.0, 0.35, uv.y) * (1.0 - smoothstep(0.0, max(half_width, 0.01), abs(uv.x - 0.5)));
	float shape = body * mix(1.0, 0.25, 1.0 - uv.y);
	float a = clamp(shape * 1.6 - (n1 * 0.6 + n2 * 0.4) * (1.2 - uv.y), 0.0, 1.0);
	a *= 1.0 - smoothstep(0.88, 1.0, uv.y); // soft base instead of a hard edge
	vec3 core = vec3(1.0, 0.8, 0.42);
	vec3 mid = vec3(1.0, 0.4, 0.06);
	vec3 tip = vec3(0.65, 0.09, 0.015);
	float heat = clamp(a * 1.4 + uv.y * 0.3 - 0.2, 0.0, 1.0);
	vec3 col = mix(tip, mid, smoothstep(0.0, 0.5, heat));
	col = mix(col, core, smoothstep(0.65, 1.0, heat));
	ALBEDO = col * intensity * gain * a;
}
