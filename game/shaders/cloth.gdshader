shader_type spatial;
render_mode cull_disabled;
// Old cloth that moves in the wind field: it hangs from its upper edge, or it
// flies from a pole (`flies`). Vertex colour R is how far a vertex is from
// what holds it, 0..1. The picture's alpha is where the cloth is torn. A
// flying cloth lies along +x of its model and turns round the model's y axis
// into the wind.

#include "res://shaders/common/wind.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float roughness = 0.94;
uniform bool flies = false;
// How long the cloth is from what holds it to its free end (metres).
uniform float long_m = 3.0;
// How far a hanging cloth may swing back before it meets a wall (metres).
uniform float behind_m = 100.0;

// Wind (m/s) that lifts a flying cloth flat, and that swings a hanging one by
// SWING of its length.
const float FULL_MS = 9.0;
const float SWING = 0.34;

varying float fold;

void vertex() {
	mat3 turn = mat3(MODEL_MATRIX);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float free = COLOR.r;
	float pull = clamp(wind_speed_at(origin + turn * VERTEX) / FULL_MS, 0.06, 1.25);
	vec3 along = vec3(wind_dir.x, 0.0, wind_dir.y);
	// no two cloths in step
	float own = fract(dot(origin.xz, vec2(0.137, 0.291))) * TAU;
	float t = wind_time + own;
	if (flies) {
		vec3 side = vec3(-along.z, 0.0, along.x);
		float lift = smoothstep(0.1, 0.9, pull);
		float reach = VERTEX.x * mix(0.45, 1.0, lift);
		float k = TAU * 1.35 / long_m;
		float turn_of = k * VERTEX.x - 5.2 * t + 0.35 * VERTEX.y / long_m * TAU;
		float high = long_m * 0.075 * mix(0.6, 1.0, lift);
		float wave = sin(turn_of) + 0.35 * sin(turn_of * 2.3 + 1.7);
		float slope = cos(turn_of) + 0.8 * cos(turn_of * 2.3 + 1.7);
		vec3 at = along * reach + side * wave * high * free;
		at.y = VERTEX.y - VERTEX.x * 0.85 * (1.0 - lift) + 0.25 * high * free * sin(turn_of * 0.6);
		VERTEX = at * turn;
		NORMAL = normalize((side - along * slope * k * high * free) * turn);
		fold = slope * free;
	} else {
		vec3 n = normalize(turn * NORMAL);
		float push = dot(along, n);
		float beat = 0.72 + 0.28 * sin(1.7 * t) * sin(0.61 * t + 1.0);
		float out_m = long_m * SWING * pull * beat * push * free * free;
		float turn_of = 5.5 * VERTEX.y / long_m + 2.4 * t + 2.2 * VERTEX.x;
		float high = long_m * 0.022 * (0.35 + pull) * free;
		out_m += high * (sin(turn_of) + 0.5 * sin(2.1 * turn_of + 3.0 * VERTEX.x));
		out_m = max(out_m, -behind_m);
		vec3 off = n * out_m + (along - n * push) * long_m * 0.10 * pull * beat * free * free;
		// what swings out is not longer for it
		off.y += dot(off, off) / max(2.0 * long_m * free, 0.01);
		VERTEX += off * turn;
		fold = cos(turn_of) * free;
		NORMAL = normalize(NORMAL + vec3(0.30 * fold * pull, 0.22 * fold * pull, 0.0));
	}
}

void fragment() {
	vec4 c = texture(albedo_map, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness;
	SPECULAR = 0.2;
	AO = 1.0 - 0.25 * clamp(-fold, 0.0, 1.0);
	// the sun shines through thin cloth
	BACKLIGHT = c.rgb * 0.18;
}
