shader_type spatial;
// The outer ring around the map (05 §4 stage 12a): far terrain colours per
// vertex (by height and slope, linear), fully rough, fogged like the terrain.
// Where a field of flowers goes on outside the map, its colours go on too.
render_mode cull_back, diffuse_lambert, specular_disabled;

#include "res://shaders/common/flower_drifts.gdshaderinc"

const int FIELDS = 6;
// Map x and z, the radius up to which flowers grow and the one where they end.
uniform vec4 fields[FIELDS];
uniform int field_count = 0;
uniform vec3 field_green : source_color = vec3(0.37, 0.40, 0.20);
uniform float origin_offset = 0.0;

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
	float grown = 0.0;
	for (int i = 0; i < field_count; i++) {
		grown = max(grown, 1.0 - smoothstep(fields[i].z, fields[i].w, distance(map, fields[i].xy)));
	}
	grown *= smoothstep(0.90, 0.97, v_up);
	if (grown > 0.0) {
		float tufts = texture(ground_noise, map / 210.0).r;
		float off = distance(v_pos, CAMERA_POSITION_WORLD);
		float share = clamp(drift_share[1] * drift_far[1] + (tufts - 0.5) * 0.5, 0.0, 1.0);
		vec3 field = mix(field_green * (0.75 + 0.5 * tufts), drift_colour(1, map, off, tufts), share);
		colour = mix(colour, field, grown);
	}
	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
