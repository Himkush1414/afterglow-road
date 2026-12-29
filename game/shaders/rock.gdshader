shader_type spatial;
// Rock objects (cliff faces, boulders): the terrain's rock layer texture,
// projected from world position onto each instance's own X-Y plane (so the
// texture runs on across neighbouring faces instead of repeating per face);
// a plain grey when the texture is missing. Lighter and darker areas and dark
// streaks where water runs down come from the same texture, read much larger
// over the world, so that they run on from face to face.

#include "res://shaders/common/area_look.gdshaderinc"

uniform bool textured = false;
uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.45);
uniform float uv_m = 6.0;
uniform float area_m = 74.0;
uniform vec2 streak_m = vec2(13.0, 160.0);

varying vec2 v_uv;
varying vec2 v_wall;
varying flat vec4 look;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	look = area_look(MODEL_MATRIX[3].xz);
	v_wall = vec2(wp.x * 0.8 + wp.z * 0.6, wp.y);
	v_uv = vec2(dot(wp, normalize(MODEL_MATRIX[0].xyz)), -dot(wp, normalize(MODEL_MATRIX[1].xyz))) / uv_m;
}

void fragment() {
	if (textured) {
		vec4 a = texture(albedo_height, v_uv);
		vec4 n = texture(normal_rough_ao, v_uv);
		vec2 d = n.rg * 2.0 - 1.0;
		float area = smoothstep(0.3, 0.7, texture(albedo_height, v_wall / area_m).a);
		float streak = smoothstep(0.5, 0.75, texture(albedo_height, v_wall / streak_m + 0.37).a);
		vec3 tone = mix(vec3(0.7, 0.71, 0.74), vec3(1.12, 1.07, 0.98), area);
		ALBEDO = looked(a.rgb * tone, look) * (1.0 - 0.32 * streak);
		NORMAL_MAP = vec3(n.rg, sqrt(max(1.0 - dot(d, d), 0.0)) * 0.5 + 0.5);
		ROUGHNESS = n.b;
		AO = n.a;
	} else {
		ALBEDO = base_color;
		ROUGHNESS = 0.9;
	}
}
