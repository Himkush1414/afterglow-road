shader_type spatial;
// The view from under water, on a sheet before the camera. The water takes the
// light away on its way down to a thing and on to the eye, red first, and
// gives back its own blue, lit from above like everything else. Beams of the
// sun stand in it, its net of light moves over the ground, and specks drift by.
render_mode depth_test_disabled, depth_draw_never, shadows_disabled, specular_disabled, fog_disabled, cull_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// Share of the light lost per metre: red, green, blue.
uniform vec3 absorption = vec3(0.36, 0.13, 0.085);
uniform vec3 water_colour : source_color = vec3(0.03, 0.17, 0.33);
// How deep the eye is, metres: the light fades with it.
uniform float eye_depth = 0.0;
// Strength of the beams, of the net of light and of the specks.
uniform float beams = 0.5;
uniform float net = 1.1;
uniform float specks = 0.5;

// Toward the sun (xyz) and how free it is of cloud (w), and its light.
global uniform vec4 plant_sun;
global uniform vec3 plant_sun_light;

const float INTO_WATER = 1.0 / 1.33;
const int BEAM_STEPS = 10;
const float BEAM_M = 22.0;
const int SPECK_LAYERS = 7;

// Slope of the moving surface over the eye: long waves and ripples on them.
vec2 ripple(vec2 p, float time) {
	vec2 s = vec2(cos(p.x * 0.9 + p.y * 0.5 + time * 1.1), cos(p.y * 0.8 - p.x * 0.6 + time * 0.9)) * 0.07;
	s += vec2(cos(p.x * 2.3 + p.y * 1.1 + time * 1.7), cos(p.y * 2.0 - p.x * 1.4 + time * 1.4)) * 0.06;
	s += vec2(cos(p.x * 4.6 + p.y * 2.9 + time * 2.6), cos(p.y * 5.1 - p.x * 2.2 - time * 2.3)) * 0.05;
	return s + vec2(cos(p.x * 9.1 - p.y * 4.3 + time * 3.4), cos(p.y * 8.3 + p.x * 5.7 + time * 3.1)) * 0.03;
}

// Light gathered by the waves into a net of bright lines, about 0.3 on average.
float light_net(vec2 p, float time) {
	vec2 q = p;
	float c = 0.0;
	for (int n = 1; n <= 4; n++) {
		float t = time * (1.0 - 2.5 / float(n + 2));
		q = p + vec2(cos(t - q.x) + sin(t + q.y), sin(t - q.y) + cos(t + q.x));
		c += 1.0 / length(vec2(p.x / (sin(q.x + t) / 0.008), p.y / (cos(q.y + t) / 0.008)));
	}
	c = 1.17 - pow(c / 4.0, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 1.0);
}

// The same, broad and soft: the cross section of the beams.
float beam(vec2 p, float time) {
	float a = sin(p.x * 1.3 + time * 0.31 + 1.7 * sin(p.y * 0.7 - time * 0.2));
	float b = sin(p.y * 1.7 - time * 0.27 + 1.5 * sin(p.x * 0.9 + time * 0.23));
	float c = sin((p.x + p.y) * 2.9 + time * 0.45);
	return pow(clamp(0.5 + 0.28 * (a + b) + 0.12 * c, 0.0, 1.0), 4.0);
}

vec3 hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0);
}

void fragment() {
	vec4 p = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	vec3 seen = p.xyz / max(p.w, 1e-9);
	float far = length(seen);
	vec3 dir = (INV_VIEW_MATRIX * vec4(seen / max(far, 1e-4), 0.0)).xyz;
	vec3 eye = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 up = normalize(VIEW_MATRIX[1].xyz);
	vec2 at = SCREEN_UV + 0.0016 * vec2(sin(SCREEN_UV.y * 23.0 + TIME * 1.3), cos(SCREEN_UV.x * 19.0 + TIME * 1.1));
	float gone = eye_depth / max(dir.y, 1e-4);  // way to the surface
	bool surface = dir.y > 0.0 && gone < far;
	float window = 1.0;
	float glint = 0.0;
	if (surface) {
		// Steeper than 48.6 degrees the world outside is seen, in a round window
		// whose edge the waves break; flatter, the surface mirrors the deep.
		far = gone;
		vec2 slope = ripple(eye.xz + dir.xz * gone, TIME) * (8.0 / (8.0 + gone));
		vec3 down = normalize(vec3(-slope.x, -1.0, -slope.y));
		vec3 out_dir = refract(dir, down, 1.33);
		float cos_in = clamp(-dot(dir, down), 0.0, 1.0);
		float cos_out = clamp(-dot(out_dir, down), 0.0, 1.0);
		float s = (1.33 * cos_in - cos_out) / (1.33 * cos_in + cos_out);
		float t = (1.33 * cos_out - cos_in) / (1.33 * cos_out + cos_in);
		window = dot(out_dir, out_dir) > 0.5 ? 1.0 - clamp(0.5 * (s * s + t * t), 0.0, 1.0) : 0.0;
		glint = smoothstep(0.05, 0.17, slope.x * 0.7 + slope.y * 0.6) * (1.0 - window);
		at = SCREEN_UV + slope * vec2(0.20, -0.20);
	}
	at = clamp(at, 0.001, 0.999);
	vec3 sun = plant_sun.xyz;
	float sun_up = smoothstep(0.02, 0.25, sun.y);
	vec3 sun_light = plant_sun_light * sun_up * plant_sun.w;
	vec3 in_water = -refract(-sun, vec3(0.0, 1.0, 0.0), INTO_WATER);
	vec2 slant = in_water.xz / max(in_water.y, 0.3);
	// What is seen, by the light that got down to it and came back from it.
	vec3 scene = textureLod(screen_tex, at, 0.0).rgb * window;
	if (!surface) {
		vec3 there = eye + dir * far;
		float deep = max(eye_depth - dir.y * far, 0.0);
		float lines = light_net((there.xz + slant * deep) * 1.15, TIME * 0.7);
		scene *= exp(-absorption * deep * 0.8) * (1.0 + net * (lines * 2.6 - 0.35) * sun_up * plant_sun.w * exp(-0.10 * deep) * smoothstep(0.0, 0.4, deep));
	}
	vec3 clear = exp(-absorption * far);
	// The water itself: bright toward the surface, dark blue into the deep.
	float height = smoothstep(-0.7, 0.9, dir.y);
	float lit = exp(-0.055 * eye_depth) * mix(0.34, 1.25, height * height);
	vec3 blue = mix(water_colour, water_colour * vec3(1.1, 1.5, 1.25), height);
	ALBEDO = blue * (1.0 - clear * (surface ? window : 1.0)) * lit + blue * glint * 1.3 * clear;
	// Beams of the sun, stepped along the way of the eye.
	float gathered = 0.0;
	float reach = min(far, BEAM_M);
	float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	for (int i = 0; i < BEAM_STEPS; i++) {
		float way = reach * (float(i) + grain) / float(BEAM_STEPS);
		float deep = eye_depth - dir.y * way;
		gathered += beam((eye.xz + dir.xz * way + slant * deep) * 0.8, TIME) * exp(-0.09 * way - 0.07 * deep);
	}
	gathered *= reach / float(BEAM_STEPS);
	float toward = 0.25 + 1.5 * pow(max(dot(dir, in_water), 0.0), 5.0);
	vec3 glow = vec3(0.25, 0.62, 0.85) * sun_light * gathered * toward * beams * 0.035;
	// Specks in the water, by the same light.
	float dust = 0.0;
	for (int i = 1; i <= SPECK_LAYERS; i++) {
		float way = 0.35 * pow(float(i), 1.35);
		if (way > far) {
			break;
		}
		vec3 q = (eye + dir * way) / 0.45 + vec3(0.05, -0.03, 0.04) * TIME;
		vec3 h = hash3(floor(q));
		vec3 off = (fract(q) - 0.15 - 0.7 * h) * 0.45;
		off -= dir * dot(off, dir);
		dust += smoothstep(0.0045 * (0.5 + h.x), 0.0, length(off)) * (0.4 + 0.6 * h.y) / (1.0 + 0.35 * way);
	}
	glow += vec3(0.55, 0.75, 0.85) * dust * specks * (0.25 * sun_light + vec3(0.02)) * exp(-0.06 * eye_depth);
	EMISSION = scene * clear * vec3(0.72, 0.92, 1.0) + glow;
	NORMAL = up;
	ROUGHNESS = 1.0;
}
