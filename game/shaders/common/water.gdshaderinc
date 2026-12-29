// Water surface shared by the phone and desktop shaders (05 §7). Light is
// absorbed on its way to the bed and back, red first (absorption, per metre),
// and what is lost is replaced by the colour of the water itself. Foam laps at
// the shore and rides on fast water. Normal maps scroll in world space on
// still water and along the ribbon on rivers, in two phases that take turns,
// so that a change of speed along the river never stretches the pattern.
// The wind raises the ripples: gusts darken the water in patches that move
// (wind.gdshaderinc). Ripples flatten with distance. Reflections come from the environment; low
// down, where a river mirrors its banks and trees and not the sky, the
// mirror turns dark (bank_mirror).

#include "res://shaders/common/wind.gdshaderinc"

// Greatest slope of a ripple.
const float MAX_TILT = 0.22;

uniform sampler2D ground_tex : filter_nearest, repeat_disable;
uniform float origin_offset = 0.0;
uniform float sample_m = 2.0;
uniform float height_scale = 0.02;
uniform float height_offset = 0.0;
uniform vec3 deep_color : source_color = vec3(0.05, 0.15, 0.2);
uniform vec3 foam_color : source_color = vec3(0.9);
// Share of the light lost per metre of water: red, green, blue.
uniform vec3 absorption = vec3(0.45, 0.25, 0.35);
// Up to this rise of the mirrored ray (0 level, 1 straight up) the mirror
// shows the banks; 0: open water, always the sky.
uniform float bank_mirror : hint_range(0.0, 1.0) = 0.0;
// Share of the sky's light the mirror gives back: less shows the colour of the
// water itself, as lakes between mountains and woods have it.
uniform float sky_mirror : hint_range(0.0, 1.0) = 1.0;
// Seconds after which a flow phase starts anew.
uniform float flow_period_s = 6.0;
// Distance at which the ripples are half as strong.
uniform float ripple_range_m = 35.0;
uniform float foam_m = 0.3;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.8;
uniform float shore_fade_m = 0.05;
// Metres a river is drawn beyond its width on each side.
uniform float bank_m = 0.0;
uniform float ripple_strength = 0.5;
uniform float normal_tile_m = 8.0;
uniform float roughness_value = 0.05;
// Scales the wind over the water (0: none).
uniform float wind_speed = 1.0;
// Ripples of still water without wind, and what each m/s of wind adds.
uniform float calm_ripple = 0.06;
uniform float wind_ripple = 0.05;
uniform bool flowing = false;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;

// Rain ripples (08 §4.5), set by Rain: intensity 0..1 and the ring look.
global uniform float rain_intensity;
global uniform float rain_ripple_cell_m;
global uniform float rain_ripple_period_s;
global uniform float rain_ripple_strength;

// Water mirrors 2 % of what is straight above it (the engine: 0.16 x this^2).
const float WATER_SPECULAR = 0.354;

// Set in each shader's vertex(): world position, flow speed (UV2.x)
// and half the drawn width of a river (UV2.y).
varying vec3 v_world;
varying float v_speed;
varying float v_half;

float ground_at_texel(ivec2 t) {
	ivec2 last = textureSize(ground_tex, 0) - ivec2(1);
	vec2 rg = texelFetch(ground_tex, clamp(t, ivec2(0), last), 0).rg;
	return (rg.r * 255.0 + rg.g * 255.0 * 256.0) * height_scale - height_offset;
}

float ground_y(vec2 xz) {
	vec2 idx = (xz + origin_offset) / sample_m;
	ivec2 i = ivec2(floor(idx));
	vec2 f = idx - vec2(i);
	float a = mix(ground_at_texel(i), ground_at_texel(i + ivec2(1, 0)), f.x);
	float b = mix(ground_at_texel(i + ivec2(0, 1)), ground_at_texel(i + ivec2(1, 1)), f.x);
	return mix(a, b, f.y);
}

// Normal tilt of rain ripples at `xz`: one ring per cell of
// rain_ripple_cell_m, from a random point at a random phase, growing to half
// a cell and fading over rain_ripple_period_s; a share of cells equal to the
// rain intensity rings in each period.
vec2 rain_ripple(vec2 xz, float time) {
	if (rain_intensity <= 0.0) {
		return vec2(0.0);
	}
	vec2 g = xz / rain_ripple_cell_m;
	vec2 cell = floor(g);
	vec2 h = fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
	float t = time / rain_ripple_period_s + h.x;
	float age = fract(t);
	float pick = fract(sin(dot(cell + floor(t), vec2(12.9898, 78.233))) * 43758.5453);
	vec2 d = g - (cell + 0.25 + 0.5 * h);
	float x = (length(d) - age * 0.5) * 24.0;
	float ring = sin(clamp(x, -3.14159, 3.14159));
	float amp = (1.0 - age) * step(pick, rain_intensity) * rain_ripple_strength;
	return normalize(d + vec2(1e-5)) * ring * amp;
}

// 0..1: how much of the water shows: none where it meets the ground (over
// shore_fade_m of depth) and at the end of a river's mesh (UV2.y: half its
// drawn width), so that the ground shapes the bank.
float water_presence(vec2 uv, float depth) {
	float shore = smoothstep(0.0, max(shore_fade_m, 0.001), depth);
	if (!flowing) {
		return shore;
	}
	return shore * (1.0 - smoothstep(v_half - bank_m * 0.5, v_half, abs(uv.x)));
}

// Share of each colour that comes back from the bed under `depth` metres of
// water, seen along `view` (toward the eye): down at an angle, then up.
vec3 water_clearness(float depth, vec3 view) {
	return exp(-absorption * depth * (1.0 + 1.0 / max(view.y, 0.35)));
}

// How much of the sky the mirror shows: none low down between the banks.
float sky_share(vec3 view, vec3 normal) {
	if (bank_mirror <= 0.0) {
		return 1.0;
	}
	return smoothstep(bank_mirror * 0.4, bank_mirror, reflect(-view, normal).y);
}

// Ripple tilts of the three layers at one flow phase.
void flow_layers(vec2 p, out vec3 na, out vec3 nb, out vec3 nc) {
	na = texture(normal_a, p / normal_tile_m).rgb * 2.0 - 1.0;
	nb = texture(normal_b, (p * vec2(0.8, 1.0) + vec2(0.37, 0.0)) / (normal_tile_m * 0.6)).rgb * 2.0 - 1.0;
	nc = texture(normal_a, (p + vec2(0.19, 0.0)) / (normal_tile_m * 0.27)).rgb * 2.0 - 1.0;
}

void water_fragment(vec2 uv, float time, float depth, float distance_m, out vec3 albedo, out vec3 normal_map, out float rough, out float foam) {
	vec3 na;
	vec3 nb;
	vec3 nc;
	if (flowing) {
		// uv = (metres across, metres along the flow); ripples are longer than
		// wide. Near the banks the water is slower.
		vec2 p = vec2(uv.x, uv.y * 0.55);
		float speed = v_speed * 0.55 * (0.35 + 0.65 * smoothstep(0.0, 0.6, depth));
		float phase = time / flow_period_s;
		float a = fract(phase);
		float b = fract(phase + 0.5);
		vec3 a0; vec3 a1; vec3 a2;
		vec3 b0; vec3 b1; vec3 b2;
		// Every turn starts at another place, or the loop would be seen.
		flow_layers(vec2(p.x + floor(phase) * 3.7, p.y - speed * flow_period_s * (a - 0.5)), a0, a1, a2);
		flow_layers(vec2(p.x + floor(phase + 0.5) * 3.7 + 11.3, p.y - speed * flow_period_s * (b - 0.5)), b0, b1, b2);
		float mix_b = abs(2.0 * a - 1.0);
		na = mix(a0, b0, mix_b);
		nb = mix(a1, b1, mix_b);
		nc = mix(a2, b2, mix_b);
	} else {
		float s = 0.05 * wind_speed;
		vec2 xz = v_world.xz;
		na = texture(normal_a, xz / normal_tile_m + vec2(s, 0.6 * s) * time).rgb * 2.0 - 1.0;
		nb = texture(normal_b, xz / (normal_tile_m * 1.7) + vec2(-0.7 * s, 0.9 * s) * time).rgb * 2.0 - 1.0;
		nc = texture(normal_a, xz / (normal_tile_m * 0.4) + vec2(0.8 * s, -1.1 * s) * time).rgb * 2.0 - 1.0;
	}
	vec3 n = normalize(vec3(na.xy + nb.xy + 0.7 * nc.xy, na.z * nb.z * nc.z));
	// Foam: a thin broken line that laps at the shore, and flecks on fast water.
	float fleck = smoothstep(0.0, 0.5, nb.x + nc.y + 0.5 * na.y);
	float lap = foam_m * (0.7 + 0.3 * sin(time * 0.9 + dot(v_world.xz, vec2(0.35, 0.27))));
	foam = (1.0 - smoothstep(0.3 * lap, lap, depth)) * fleck;
	if (flowing) {
		foam = max(foam, smoothstep(0.6, 1.6, na.x + nb.y + nc.x) * smoothstep(1.0, 1.6, v_speed));
	}
	foam *= foam_amount;
	albedo = mix(deep_color, foam_color, foam);
	// Far off, many ripples share a pixel: the mirror blurs instead of glittering.
	float near = ripple_range_m / (ripple_range_m + distance_m);
	float strength = (flowing ? ripple_strength : min(calm_ripple + wind_ripple * wind_speed * wind_speed_at(v_world), 0.6)) * near;
	n.xy *= strength * (1.0 - foam * 0.7);
	n.xy += rain_ripple(v_world.xz, time) * near;
	// Water never stands steeper than this; a steeper mirror would show what
	// is below the horizon.
	n.xy *= min(1.0, MAX_TILT * n.z / max(length(n.xy), 1e-4));
	normal_map = normalize(n) * 0.5 + 0.5;
	rough = mix(roughness_value + 0.12 * (1.0 - near), 0.7, foam);
}
