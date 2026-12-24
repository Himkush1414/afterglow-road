shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Small things that float: they go up and down with the slow waves of still
// water. UV2.x: how much a vertex follows the water (1 fully, 0 not at all).
#include "res://shaders/common/still_waves.gdshaderinc"

uniform vec4 tint : source_color = vec4(1.0);
// Height of the waves here (0: running water, or water drawn without waves).
uniform float wave_m = 0.0;
uniform float wave_range_m = 200.0;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	at.y += still_wave(at.xz, cam.xz, wave_range_m, TIME) * wave_m * UV2.x;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
}

void fragment() {
	ALBEDO = tint.rgb * COLOR.rgb;
	ALPHA = tint.a * COLOR.a;
	ROUGHNESS = 0.6;
}
