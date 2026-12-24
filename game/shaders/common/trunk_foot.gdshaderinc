// The foot of a trunk: soil splashed up from the ground and moss above it
// (rgb the colour, a how many metres up it goes; 0 = none).
global uniform vec4 trunk_soil;
global uniform vec4 trunk_moss;

// Needs wind.gdshaderinc (its noise image). Bark colour `c` at world position `pos`, `up` metres above the ground.
// `open` is the bark's own height (0 in its cracks), where both hold best.
// Moss grows on the shaded side (north = -z) and in patches.
vec3 trunk_foot(vec3 c, vec3 pos, vec3 out_dir, float up, float open) {
	float patchy = textureLod(wind_noise, vec2(pos.x + pos.z, pos.y) / 9.0, 0.0).r;
	float ragged = (patchy - 0.5) * 1.2 + (0.5 - open) * 0.7;
	if (trunk_moss.a > 0.0) {
		float north = 0.5 - 0.5 * out_dir.z;
		float reach = trunk_moss.a * (0.25 + 0.75 * north);
		float moss = smoothstep(0.0, 0.35, 1.0 - up / reach + ragged) * (0.45 + 0.4 * north);
		c = mix(c, trunk_moss.rgb * (0.7 + 0.6 * open), moss);
	}
	if (trunk_soil.a > 0.0) {
		float soil = smoothstep(0.0, 0.8, 1.0 - up / trunk_soil.a + ragged * 0.6);
		c = mix(c, trunk_soil.rgb, soil * 0.85);
	}
	return c;
}
