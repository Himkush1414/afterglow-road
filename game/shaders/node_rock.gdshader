shader_type spatial;
// Rocks and heaps to gather at: a ground texture laid on from three sides in
// the object's own space, tinted, with veins of ore and a darker, damp foot.

uniform bool textured = false;
uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.45);
uniform vec3 tint = vec3(1.0);
uniform float uv_m = 1.8;
// Veins: colour, how much of the surface they take (0: none), and shine.
uniform vec3 vein_color : source_color = vec3(0.3);
uniform float vein_share : hint_range(0.0, 1.0) = 0.0;
uniform float vein_metal : hint_range(0.0, 1.0) = 0.0;
// Brighter while it is looked at.
uniform float gain = 1.0;

varying vec3 v_at;
varying vec3 v_n;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_at = VERTEX * size;
	v_n = NORMAL;
}

void fragment() {
	vec3 w = pow(abs(normalize(v_n)), vec3(6.0));
	w /= w.x + w.y + w.z;
	vec3 p = v_at / uv_m;
	vec3 c = base_color;
	vec4 n = vec4(0.5, 0.5, 0.9, 1.0);
	if (textured) {
		c = texture(albedo_height, p.zy).rgb * w.x + texture(albedo_height, p.xz).rgb * w.y
				+ texture(albedo_height, p.xy).rgb * w.z;
		n = texture(normal_rough_ao, p.zy) * w.x + texture(normal_rough_ao, p.xz) * w.y
				+ texture(normal_rough_ao, p.xy) * w.z;
	}
	c *= tint;
	float metal = 0.0;
	float rough = n.b;
	if (vein_share > 0.0) {
		// bands that run through the rock, bent and broken by noise
		vec2 bend = texture(ground_noise, v_at.xy * 0.21 + v_at.z * 0.13).rg - 0.5;
		float band = abs(fract(dot(v_at, vec3(0.45, 1.1, 0.35)) + bend.x * 1.6) - 0.5) * 2.0;
		float patchy = texture(ground_noise, v_at.zy * 0.6 + bend).g * 0.35;
		float vein = smoothstep(vein_share + 0.08, vein_share - 0.2, band + patchy);
		c = mix(c, vein_color * (0.45 + 0.8 * patchy / 0.35) * (0.5 + 1.4 * dot(c, vec3(0.33))), vein);
		metal = vein * vein_metal;
		rough = mix(rough, 0.45, vein * vein_metal);
	}
	float foot = smoothstep(0.45, 0.0, v_at.y);
	ALBEDO = c * (1.0 - 0.35 * foot) * gain;
	vec2 d = n.rg * 2.0 - 1.0;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(w.x * vec3(0.0, d.y, d.x) + w.y * vec3(d.x, 0.0, d.y) + w.z * vec3(d.x, d.y, 0.0), 0.0)).xyz * 0.6);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.25;
	AO = n.a;
}
