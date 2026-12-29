shader_type spatial;
render_mode world_vertex_coords;
// Large rocks: the terrain's rock texture from the three world axes, so that
// it neither stretches on a side nor repeats from rock to rock; lighter and
// darker areas and streaks read much larger from the same texture; moss on top
// and near the ground, in patches; a dark wet band above a lake.
// INSTANCE_CUSTOM: moss 0..1, tone 0..1, then above the origin of the rock: the
// level of the water beside it (far below when there is none) and the ground.

#include "res://shaders/common/area_look.gdshaderinc"

uniform bool textured = false;
uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_ah : source_color, filter_linear_mipmap, repeat_enable;
uniform bool mossy = false;
uniform vec3 base_color : source_color = vec3(0.45);
uniform float uv_m = 3.2;
uniform float area_m = 23.0;
uniform float moss_m = 1.6;
uniform float wetness = 0.0;
// The mesh says in its colour (red) where water runs over it.
uniform bool wet_by_colour = false;
// One sample from the main axis instead of three, for weak devices.
uniform bool single_axis = false;

varying vec3 v_pos;
varying vec3 v_normal;
varying flat vec4 v_own;
varying float v_wet;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
	v_wet = wet_by_colour ? COLOR.r : 0.0;
	v_own = INSTANCE_CUSTOM;
	v_own.zw += MODEL_MATRIX[3].y;
}

vec3 axis_share(vec3 n) {
	vec3 w = pow(abs(n), vec3(5.0));
	if (single_axis) {
		w = step(w.yzx, w) * step(w.zxy, w);
	}
	return w / max(w.x + w.y + w.z, 1e-4);
}

void fragment() {
	vec3 n = normalize(v_normal);
	vec3 share = axis_share(n);
	vec3 p = v_pos / uv_m;
	float up = v_pos.y - v_own.w;
	vec3 rock = base_color;
	vec3 bent = n;
	float rough = 0.9;
	float ao = 1.0;
	float grain = 0.5;
	if (textured) {
		vec4 a = vec4(0.0);
		vec4 d = vec4(0.0);
		vec3 push = vec3(0.0);
		if (share.x > 0.02) {
			a += texture(albedo_height, p.zy * vec2(1.0, -1.0)) * share.x;
			vec4 t = texture(normal_rough_ao, p.zy * vec2(1.0, -1.0));
			d += t * share.x;
			push += vec3(0.0, 1.0 - t.g * 2.0, t.r * 2.0 - 1.0) * share.x;
		}
		if (share.y > 0.02) {
			a += texture(albedo_height, p.xz) * share.y;
			vec4 t = texture(normal_rough_ao, p.xz);
			d += t * share.y;
			push += vec3(t.r * 2.0 - 1.0, 0.0, t.g * 2.0 - 1.0) * share.y;
		}
		if (share.z > 0.02) {
			a += texture(albedo_height, p.xy * vec2(1.0, -1.0)) * share.z;
			vec4 t = texture(normal_rough_ao, p.xy * vec2(1.0, -1.0));
			d += t * share.z;
			push += vec3(t.r * 2.0 - 1.0, 1.0 - t.g * 2.0, 0.0) * share.z;
		}
		bent = normalize(n + push * 0.9);
		rough = d.b;
		ao = d.a;
		grain = a.a;
		vec2 wall = vec2(v_pos.x * 0.8 + v_pos.z * 0.6, v_pos.y);
		float area = smoothstep(0.3, 0.7, texture(albedo_height, (wall + v_own.y * 37.0) / area_m).a);
		float streak = smoothstep(0.5, 0.78, texture(albedo_height, wall / vec2(2.3, 21.0) + 0.37).a) * (1.0 - abs(n.y));
		rock = a.rgb * mix(vec3(0.74, 0.75, 0.77), vec3(1.16, 1.11, 1.02), area) * mix(0.86, 1.12, v_own.y) * (1.0 - 0.3 * streak);
	}
	float green = 0.0;
	if (mossy) {
		float patches = texture(albedo_height, v_pos.xz / 7.3 + v_pos.y / 11.0).a * 0.6 + grain * 0.4;
		float seat = max(smoothstep(0.35, 0.85, n.y), 0.75 * (1.0 - smoothstep(0.1, 0.9, up)));
		green = smoothstep(0.0, 0.16, seat * v_own.x * 1.5 - patches);
		vec3 moss = texture(moss_ah, (share.y > 0.4 ? v_pos.xz : vec2(v_pos.x + v_pos.z, v_pos.y)) / moss_m).rgb;
		rock = mix(rock, moss * 0.9, green);
		bent = normalize(mix(bent, n, green * 0.5));
		rough = mix(rough, 0.95, green);
	}
	// soil and shade where the rock leaves the ground
	rock *= mix(0.62, 1.0, smoothstep(-0.05, 0.35, up + (grain - 0.5) * 0.3));
	float over = v_pos.y - v_own.z + (grain - 0.5) * 0.12;
	float soaked = max(1.0 - smoothstep(0.12, 0.3, over), wetness * clamp(0.4 + n.y, 0.0, 1.0));
	soaked = max(soaked, v_wet);
	ALBEDO = looked(rock, area_look(v_pos.xz)) * mix(1.0, 0.48, soaked);
	ROUGHNESS = mix(rough, 0.38, soaked * (1.0 - 0.5 * green));
	AO = ao;
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
}
