shader_type spatial;
// Large bodies that lay in the weather for ages: old bones, carved slabs, worn
// figures. Their shape is modelled; a picture of the surface is laid on from
// three sides, once in its size and once larger, so that it does not repeat.
// The grain of the picture (its u) runs along z of the model, or along `grain`
// 1: y. COLOR: how much open sky reaches the place, how deep it lies in a crack,
// how much grows there, and how much it is of the second colour (horn).

#include "res://shaders/common/area_look.gdshaderinc"

uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_ah : source_color, filter_linear_mipmap, repeat_enable;
uniform bool mossy = false;
uniform float map_m = 5.0;
uniform int grain = 0;
uniform float relief = 1.5;
// How far the surface is one even colour (teeth), 0..1.
uniform float plain : hint_range(0.0, 1.0) = 0.0;
uniform vec3 second_colour : source_color = vec3(0.3);
uniform float wetness = 0.0;
instance uniform float moss : hint_range(0.0, 1.0) = 0.4;
instance uniform vec4 tint : source_color = vec4(1.0);

varying vec3 v_pos;
varying vec3 v_normal;
varying flat vec4 look;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
	look = area_look(MODEL_MATRIX[3].xz);
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

#include "res://shaders/common/ivy.gdshaderinc"

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	vec3 n = normalize(v_normal);
	vec3 w = pow(abs(n), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec3 p = v_pos / map_m;
	// u runs with the grain on the sides and on top, across it in front
	vec2 at[3];
	at[0] = grain == 1 ? p.yz : p.zy;
	at[1] = p.zx;
	at[2] = grain == 1 ? p.yx : p.xy;
	vec4 a = vec4(0.0);
	vec4 d = vec4(0.0);
	vec3 bend = vec3(0.0);
	for (int k = 0; k < 3; k++) {
		if (w[k] < 0.02) {
			continue;
		}
		vec4 a1 = texture(albedo_height, at[k]);
		vec4 d1 = texture(normal_rough_ao, at[k]);
		vec4 a2 = texture(albedo_height, at[k] * 0.27 + 0.37);
		vec4 d2 = texture(normal_rough_ao, at[k] * 0.27 + 0.37);
		a += w[k] * vec4(mix(a1.rgb, a2.rgb, 0.45), a1.a * 0.5 + a2.a * 0.5);
		d += w[k] * vec4(d1.rg - 0.5 + (d2.rg - 0.5) * 0.9, d1.b, min(d1.a, d2.a));
		vec2 s = d1.rg - 0.5 + (d2.rg - 0.5) * 0.9;
		if (k == 0) {
			bend += w.x * (grain == 1 ? vec3(0.0, s.x, s.y) : vec3(0.0, s.y, s.x));
		} else if (k == 1) {
			bend += w.y * vec3(s.y, 0.0, s.x);
		} else {
			bend += w.z * (grain == 1 ? vec3(s.y, s.x, 0.0) : vec3(s.x, s.y, 0.0));
		}
	}
	if (plain > 0.0) {
		a.rgb = mix(a.rgb, textureLod(albedo_height, vec2(0.5), 12.0).rgb * 1.15, plain);
	}
	float broad = noise(v_pos.xz * 0.11 + v_pos.y * 0.07);
	float middle = noise(v_pos.zy * 0.43 + v_pos.x * 0.31);
	vec3 color = a.rgb * tint.rgb * mix(0.84, 1.14, broad) * mix(0.93, 1.07, middle);
	color = mix(color, second_colour * (0.35 + 1.5 * dot(a.rgb, vec3(0.5))), COLOR.a);
	// dirt stays in the cracks and where no rain washes; it bleaches on top
	color *= mix(1.0, 0.35, COLOR.g) * mix(0.24, 1.0, smoothstep(0.10, 0.7, COLOR.r));
	color = mix(color, vec3(dot(color, vec3(0.36, 0.4, 0.24))) * 1.16, 0.45 * smoothstep(0.3, 0.9, n.y));
	float streak = smoothstep(0.52, 0.86, noise(vec2((v_pos.x + v_pos.z) * 1.5, v_pos.y * 0.10)));
	color *= 1.0 - 0.34 * streak * (1.0 - abs(n.y));
	float rough = d.b;
	vec3 bent = normalize(n + bend * relief);
	float green = 0.0;
	if (mossy) {
		float patches = noise(v_pos.xz * 0.5 + v_pos.y * 0.6) * 0.55 + noise(v_pos.zy * 2.3 + v_pos.x) * 0.2 + a.a * 0.25;
		float seat = max(smoothstep(0.35, 0.85, n.y) * 0.75, 1.3 * COLOR.b);
		green = smoothstep(0.0, 0.22, seat * moss * 1.5 - patches);
		vec3 grown = texture(moss_ah, (n.y > 0.5 ? v_pos.xz : vec2(v_pos.x + v_pos.z, v_pos.y)) / 1.9).rgb;
		color = mix(color, grown * 0.8, green * 0.92);
		bent = normalize(mix(bent, n, green * 0.5));
		rough = mix(rough, 0.95, green);
	}
	if (mossy && COLOR.b > 0.25) {  // ivy hangs where much grows
		vec2 side = abs(n.x) > abs(n.z) ? v_pos.zy : v_pos.xy;
		float pixel = max(length(fwidth(side)), 1e-4);
		float tongue = noise(vec2(side.x * 0.34, side.y * 0.05)) * 0.5 + noise(vec2(side.x * 1.3, side.y * 0.2)) * 0.35 + noise(side * 2.6) * 0.25 - 0.05;
		vec3 turn;
		vec3 leaf_colour;
		float leaves = ivy(side, pixel, COLOR.b * moss * 2.4 - 0.22 - tongue, middle, leaf_colour, turn);
		// bunches of leaves with shade between them, seen from any distance
		float bunch = noise(side * vec2(2.2, 1.6)) * 0.6 + noise(side * vec2(6.5, 5.0)) * 0.4;
		color = mix(color, leaf_colour * mix(0.35, 1.9, smoothstep(0.25, 0.75, bunch)), leaves);
		bent = normalize(mix(bent, n + (abs(n.x) > abs(n.z) ? vec3(0.0, turn.yx) : vec3(turn.xy, 0.0)), leaves));
		rough = mix(rough, 0.62, leaves);
		green = max(green, leaves);
	}
	float soak = wetness * clamp(0.45 + n.y, 0.0, 1.0);
	ALBEDO = looked(color, look) * mix(1.0, 0.5, soak);
	ROUGHNESS = mix(rough, 0.34, soak * (1.0 - 0.5 * green));
	SPECULAR = 0.35;
	AO = COLOR.r * d.a;
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(FRONT_FACING ? bent : -bent, 0.0)).xyz);
}
