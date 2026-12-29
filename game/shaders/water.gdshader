shader_type spatial;
render_mode cull_disabled;
// Water, phone path (no screen textures, no vertex waves): the bed shows
// through by as much as the middle of the colours comes back from it.
#include "res://shaders/common/water.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_speed = UV2.x;
	v_half = UV2.y;
}

void fragment() {
	vec3 albedo;
	vec3 nm;
	float rough;
	float foam;
	float depth = max(v_world.y - ground_y(v_world.xz), 0.0);
	vec3 view = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	water_fragment(UV, TIME, depth, length(VERTEX), albedo, nm, rough, foam);
	ALBEDO = albedo;
	ALPHA = COLOR.a * water_presence(UV, depth) * max(1.0 - water_clearness(depth, view).g * 0.9, foam);
	NORMAL_MAP = nm;
	ROUGHNESS = rough;
	SPECULAR = WATER_SPECULAR * sky_mirror * mix(0.35, 1.0, sky_share(view, vec3(0.0, 1.0, 0.0)));
}
