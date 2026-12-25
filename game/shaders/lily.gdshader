shader_type spatial;
render_mode cull_disabled;
// Leaves and flowers on still water. They go up and down with its slow waves.
// COLOR.rgb: colour; COLOR.a: 1 on a leaf, 0 on a flower. UV: from the middle
// of a leaf (0) to its edge (1), and the way round it (0..1).
#include "res://shaders/common/still_waves.gdshaderinc"

uniform float wave_m = 0.0;
uniform float wave_range_m = 200.0;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	at.y += still_wave(at.xz, cam.xz, wave_range_m, TIME) * wave_m;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
}

void fragment() {
	float leaf = COLOR.a;
	float vein = abs(fract(UV.y * 14.0) - 0.5) * 2.0;
	float line = (1.0 - smoothstep(0.0, 0.22, vein)) * leaf * (1.0 - 0.6 * UV.x);
	vec3 c = COLOR.rgb * (1.0 + 0.35 * line) * mix(1.0, 0.82 + 0.3 * smoothstep(0.75, 1.0, UV.x), leaf);
	ALBEDO = FRONT_FACING ? c : c * vec3(0.75, 0.45, 0.4);
	ROUGHNESS = mix(0.6, 0.38, leaf);
	SPECULAR = 0.35;
	BACKLIGHT = c * mix(0.5, 0.15, leaf);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
