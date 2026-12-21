shader_type spatial;
render_mode cull_disabled;
// Water, phone path (no screen textures, no vertex waves).
#include "res://shaders/common/water.gdshaderinc"

// Opacity over the bed, from shallow to deep.
uniform float shallow_opacity = 0.35;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_speed = UV2.x;
	v_half = UV2.y;
}

void fragment() {
	vec3 albedo;
	vec3 nm;
	float rough;
	float depth = max(v_world.y - ground_y(v_world.xz), 0.0);
	water_fragment(UV, TIME, depth, albedo, nm, rough);
	ALBEDO = albedo;
	ALPHA = water_presence(UV, depth) * mix(shallow_opacity, 1.0, water_deepness(depth));
	NORMAL_MAP = nm;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
}
