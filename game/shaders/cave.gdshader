shader_type spatial;
render_mode ambient_light_disabled, diffuse_lambert, specular_schlick_ggx;
// The rock inside a cave. Neither the sky nor the sun reaches it: what light
// there is was worked out with the model. COLOR.rgb: the light of what shines in
// the cave, COLOR.a: how much day comes in from the mouths. UV: how deep it lies
// in a fold (x, 0 deep) and how wet it is (y, below 0: how much snow lies on it).

uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float map_m = 4.0;
uniform vec3 tint : source_color = vec3(0.62, 0.66, 0.74);
uniform float gain = 1.0;
// How strong the painted light is.
uniform float glow = 1.5;
// The little that is always left, so that nobody is ever quite blind.
uniform vec3 least : source_color = vec3(0.10, 0.17, 0.22);
// Light of the day at the mouths (Caves).
global uniform vec4 cave_day;

varying vec3 v_pos;
varying vec3 v_normal;
varying vec4 v_light;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
	v_light = COLOR;
}

void fragment() {
	vec3 n = normalize(v_normal);
	vec3 w = pow(abs(n), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec3 p = v_pos / map_m;
	vec2 at[3];
	at[0] = p.zy;
	at[1] = p.zx;
	at[2] = p.xy;
	vec3 a = vec3(0.0);
	float rough = 0.0;
	float ao = 0.0;
	vec3 bend = vec3(0.0);
	for (int k = 0; k < 3; k++) {
		if (w[k] < 0.03) {
			continue;
		}
		vec4 a1 = texture(albedo_height, at[k]);
		vec4 a2 = texture(albedo_height, at[k] * 0.23 + 0.37);
		vec4 d1 = texture(normal_rough_ao, at[k]);
		vec4 d2 = texture(normal_rough_ao, at[k] * 0.23 + 0.37);
		vec2 s = (d1.rg - 0.5) + (d2.rg - 0.5) * 1.2;
		a += w[k] * mix(a1.rgb, a2.rgb, 0.5);
		rough += w[k] * d1.b;
		ao += w[k] * d1.a * d2.a;
		bend += w[k] * (k == 0 ? vec3(0.0, -s.y, s.x) : k == 1 ? vec3(-s.y, 0.0, s.x) : vec3(s.x, -s.y, 0.0));
	}
	vec3 bent = normalize(n + bend * 1.5);
	float wet = smoothstep(0.2, 0.9, UV.y);
	vec3 colour = a * tint * gain * mix(1.0, 0.55, wet);
	float white = smoothstep(0.35, 0.65, -UV.y + (rough - 0.6) * 0.5);
	colour = mix(colour, vec3(0.55, 0.60, 0.67), white);
	// The painted light comes from all sides: folds and the small relief shade it.
	float shade = mix(0.25, 1.0, UV.x) * ao * (0.72 + 0.28 * clamp(dot(bent, n) * 4.0 - 3.0, 0.0, 1.0));
	shade *= 0.8 + 0.35 * bent.y * (1.0 - white);
	vec3 light = v_light.rgb * v_light.rgb * 1.6 * glow + least + v_light.a * v_light.a * cave_day.rgb;
	ALBEDO = colour;
	EMISSION = colour * light * shade;
	// On wet rock the glow lies as a sheen where one looks along it.
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 4.0);
	EMISSION += light * wet * rim * 0.10 * shade;
	NORMAL = normalize((VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * bent, 0.0)).xyz);
	ROUGHNESS = mix(rough, 0.22, wet * 0.8);
	SPECULAR = 0.4;
}

void light() {
	float open = LIGHT_IS_DIRECTIONAL ? smoothstep(0.35, 0.8, v_light.a) : 1.0;
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += nl * ATTENUATION * LIGHT_COLOR * open / PI;
	float h = clamp(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0, 1.0);
	float shine = mix(6.0, 90.0, 1.0 - ROUGHNESS);
	SPECULAR_LIGHT += pow(h, shine) * nl * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT * open * (1.0 - ROUGHNESS) * 0.3;
}
