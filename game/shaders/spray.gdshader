shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled;
// Spray over the foot of a fall: soft round puffs (particles) that take the
// light from every side alike, since a cloud of drops has no dark side.
// COLOR.a: strength of the puff.

const float SHARE_OF_SUN = 0.35;

void vertex() {
	mat4 turned = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * turned * mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	NORMAL = (vec4(0.0, 1.0, 0.0, 0.0) * MODELVIEW_MATRIX).xyz;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = COLOR.rgb;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALPHA = COLOR.a * smoothstep(1.0, 0.0, r);
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * SHARE_OF_SUN / PI;
	} else {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * SHARE_OF_SUN / PI;
	}
}
