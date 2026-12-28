shader_type spatial;
// The view from under water, on a sheet before the camera: the water between
// the eye and what it sees takes the light away, red first, and gives back its
// own colour, lit from above like everything else.
render_mode depth_test_disabled, depth_draw_never, shadows_disabled, specular_disabled, fog_disabled, cull_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// Share of the light lost per metre: red, green, blue.
uniform vec3 absorption = vec3(0.30, 0.10, 0.12);
uniform vec3 water_colour : source_color = vec3(0.055, 0.23, 0.25);
// How deep the eye is, metres: the light fades with it.
uniform float eye_depth = 0.0;

// Up through the surface, the world outside shows only in a round window this
// steep (cosine from straight up: 48.6 degrees); flatter, the surface mirrors
// the lit water under it.
const float WINDOW_COS = 0.66;
const float WINDOW_SOFT = 0.07;

// Slope of the moving surface over the eye.
vec2 ripple(vec2 p, float time) {
	return vec2(sin(p.x * 2.3 + p.y * 1.1 + time * 1.7) + 0.6 * sin(p.y * 5.1 - p.x * 2.2 - time * 2.3),
		sin(p.y * 2.0 - p.x * 1.4 + time * 1.4) + 0.6 * sin(p.x * 4.6 + p.y * 2.9 + time * 2.6)) / 1.6;
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0);
}

void fragment() {
	vec4 p = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	vec3 seen = p.xyz / max(p.w, 1e-9);
	vec3 up = normalize(VIEW_MATRIX[1].xyz);
	float far = length(seen);
	vec3 ray = seen / max(far, 1e-4);
	float rise = dot(ray, up);
	vec2 at = SCREEN_UV;
	float through = 0.0;
	float window = 0.0;
	float gone = eye_depth / max(rise, 1e-4);  // way to the surface
	if (rise > 0.0 && gone < far) {
		far = gone;
		vec3 dir = (INV_VIEW_MATRIX * vec4(ray, 0.0)).xyz;
		vec3 eye = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		vec2 tilt = ripple(eye.xz + dir.xz * gone, TIME) * min(1.0, 6.0 / gone);
		through = 1.0;
		window = smoothstep(WINDOW_COS - WINDOW_SOFT, WINDOW_COS + WINDOW_SOFT, rise + 0.10 * tilt.x);
		at = clamp(SCREEN_UV + tilt * 0.018, 0.001, 0.999);
		window += (1.0 - window) * 0.10 * max(tilt.y, 0.0);  // glints in the mirror
	}
	vec3 clear = exp(-absorption * far);
	float deep = exp(-0.12 * eye_depth) * mix(0.65, 1.15, smoothstep(-0.6, 0.8, rise));
	float shown = mix(1.0, window, through);
	ALBEDO = water_colour * (1.0 - clear * shown) * deep;
	EMISSION = textureLod(screen_tex, at, 0.0).rgb * clear * shown;
	NORMAL = up;
	ROUGHNESS = 1.0;
}
