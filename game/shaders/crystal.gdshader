shader_type spatial;
render_mode ambient_light_disabled;
// Crystals that shine by themselves. COLOR.rgb: their colour; they breathe
// slowly, each in its own time, and are brighter where one looks through an edge.

uniform float gain = 2.0;

varying vec3 v_pos;
varying vec3 v_colour;

void vertex() {
	v_pos = VERTEX;
	v_colour = COLOR.rgb;
}

void fragment() {
	float look = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float own = fract(sin(dot(floor(v_pos / 7.0), vec3(12.99, 78.23, 37.72))) * 43758.5);
	float breath = 0.86 + 0.14 * sin(TIME * (0.5 + 0.4 * own) + own * 6.28);
	// veins inside
	float vein = sin(v_pos.y * 9.0 + sin(v_pos.x * 5.0 + v_pos.z * 4.0) * 2.0) * 0.5 + 0.5;
	vec3 c = v_colour * v_colour;
	ALBEDO = c * 0.25;
	EMISSION = (c * (0.55 + 0.5 * vein * look) + mix(c, vec3(1.0), 0.15) * pow(1.0 - look, 3.0) * 0.7) * gain * breath;
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
}
