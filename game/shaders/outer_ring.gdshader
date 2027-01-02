shader_type spatial;
// The outer ring around the map (05 §4 stage 12a): far terrain colours per
// vertex (by height and slope, linear), fully rough, fogged like the terrain.
// Where a field of flowers goes on outside the map, its colours go on too.
render_mode cull_back, diffuse_lambert, specular_disabled;

#include "res://shaders/common/flower_drifts.gdshaderinc"
#include "res://shaders/common/area_look.gdshaderinc"

const int FIELDS = 6;
// Map x and z, the radius up to which flowers grow and the one where they end.
uniform vec4 fields[FIELDS];
uniform int field_count = 0;
uniform vec3 field_green : source_color = vec3(0.37, 0.40, 0.20);
uniform float origin_offset = 0.0;
// Snow lies from about this height on where it is not too steep (0: none).
uniform float snow_from_m = 0.0;
// A stretch of land where it starts lower: map x and z, the radius with the
// whole effect and the one without, and by how many metres.
uniform vec4 snow_low = vec4(0.0);
uniform float snow_lower_m = 0.0;

// Woods on gentle ground: the share of the land they cover, and up to WOODS
// stretches of land with two colours each (xy map, z full within, w none
// beyond; the first one is everywhere).
const int WOODS = 4;
uniform float woods_share = 0.0;
uniform int woods_count = 0;
uniform vec4 woods_at[WOODS];
uniform vec3 woods_dark[WOODS] : source_color;
uniform vec3 woods_light[WOODS] : source_color;

// The colour of the land at `map` with meadows and woods on it.
vec3 wooded(vec3 ground, vec2 map, float gentle) {
	// Each size turned another way: no two of them repeat together.
	vec2 a = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80)) * map;
	vec2 b = mat2(vec2(0.34, 0.94), vec2(-0.94, 0.34)) * map;
	float stand = texture(ground_noise, a / 7300.0 + 0.31).r * 0.5 + texture(ground_noise, b / 2900.0).r * 0.3
			+ texture(ground_noise, map / 790.0).r * 0.2;
	float crowns = texture(ground_noise, b / 130.0).r;
	float kinds = texture(ground_noise, a / 1900.0 + 0.5).r * 0.6 + texture(ground_noise, map / 410.0).r * 0.4;
	// Meadows are not all the same either.
	ground *= 0.78 + 0.44 * texture(ground_noise, map / 520.0 + 0.7).r;
	vec3 dark = woods_dark[0];
	vec3 light = woods_light[0];
	for (int i = 1; i < woods_count; i++) {
		float here = 1.0 - smoothstep(woods_at[i].z, woods_at[i].w, distance(map, woods_at[i].xy));
		dark = mix(dark, woods_dark[i], here);
		light = mix(light, woods_light[i], here);
	}
	vec3 leaves = mix(dark, light, smoothstep(0.3, 0.7, kinds)) * (0.55 + 0.7 * crowns);
	float edge = 1.0 - woods_share;
	return mix(ground, leaves, smoothstep(edge - 0.05, edge + 0.05, stand + (crowns - 0.5) * 0.08) * gentle);
}

// Gullies and ledges the coarse mesh has no room for: the slope of the noise
// at two sizes, for steep ground.
vec2 rock_slope(vec2 map) {
	const vec2 OFF = vec2(0.006, 0.0);
	vec2 g = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec2 at = map / (i == 0 ? 2600.0 : 900.0);
		float here = texture(ground_noise, at).r;
		g += vec2(texture(ground_noise, at + OFF.xy).r - here, texture(ground_noise, at + OFF.yx).r - here);
	}
	return g / OFF.x;
}

varying vec3 v_colour;
varying vec3 v_pos;
varying float v_up;

void vertex() {
	v_colour = COLOR.rgb;
	v_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = NORMAL.y;
}

void fragment() {
	vec3 colour = v_colour;
	vec2 map = v_pos.xz + origin_offset;
	if (woods_count > 0) {
		colour = wooded(colour, map, smoothstep(0.84, 0.93, v_up));
	}
	float grown = 0.0;
	for (int i = 0; i < field_count; i++) {
		grown = max(grown, 1.0 - smoothstep(fields[i].z, fields[i].w, distance(map, fields[i].xy)));
	}
	grown *= smoothstep(0.90, 0.97, v_up);
	if (grown > 0.0) {
		float tufts = texture(ground_noise, map / 210.0).r;
		float off = distance(v_pos, CAMERA_POSITION_WORLD);
		float share = clamp(drift_share[1] * drift_far[1] + (tufts - 0.5) * 0.5, 0.0, 1.0) * drift_grown(1, map);
		vec3 field = mix(field_green * (0.75 + 0.5 * tufts), drift_colour(1, map, off, tufts), share);
		colour = mix(colour, field, grown);
	}
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float steep = 1.0 - smoothstep(0.80, 0.97, v_up);
	vec2 g = rock_slope(map);
	n = normalize(n - vec3(g.x, 0.0, g.y) * 0.13 * steep);
	float worn = texture(ground_noise, map / 1100.0).g;
	colour *= mix(1.0, 0.70 + 0.6 * worn, steep);
	colour = looked(colour, area_look(v_pos.xz));
	if (snow_from_m > 0.0) {
		float low = snow_lower_m > 0.0 ? 1.0 - smoothstep(snow_low.z, snow_low.w, distance(map, snow_low.xy)) : 0.0;
		float from = snow_from_m - snow_lower_m * low;
		float lies = smoothstep(-60.0, 160.0, v_pos.y - from - (worn - 0.5) * 420.0);
		// There it holds on steeper rock too, and is as white as the land inside.
		lies *= smoothstep(0.42 - 0.27 * low, 0.66 - 0.12 * low, n.y + (worn - 0.5) * 0.25 * low);
		// The skirt at the foot is upright and would show as a bare strip.
		vec3 face = normalize(cross(dFdx(v_pos), dFdy(v_pos)));
		lies = mix(lies, 1.0, low * (1.0 - smoothstep(0.02, 0.08, abs(face.y))));
		colour = mix(colour, mix(vec3(0.80, 0.84, 0.90), vec3(0.40, 0.45, 0.52), low), lies);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
