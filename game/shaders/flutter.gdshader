shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_disabled;
// A small winged thing over the flowers. VERTEX.x: how far out on the wing.
// INSTANCE_CUSTOM: r phase, g which of the colours, b 1 in flight and 0 at
// rest on a flower with the wings folded up, a its size (0: gone).

uniform vec3 colours[4] : source_color;
uniform float beats_per_s = 8.0;

varying flat vec3 tone;
varying float edge;

void vertex() {
	float phase = INSTANCE_CUSTOM.r * TAU;
	float flying = sin(TIME * beats_per_s * TAU + phase) * 0.95 + 0.25;
	float resting = 1.25 + 0.2 * sin(TIME * 1.7 + phase);
	float up = mix(resting, flying, INSTANCE_CUSTOM.b);
	float out_m = abs(VERTEX.x);
	VERTEX = vec3(sign(VERTEX.x) * out_m * cos(up), VERTEX.y + out_m * sin(up), VERTEX.z) * INSTANCE_CUSTOM.a;
	NORMAL = vec3(0.0, 1.0, 0.0);
	tone = colours[int(INSTANCE_CUSTOM.g * 3.99)];
	edge = UV.x;
}

void fragment() {
	// darker toward the rim of the wing
	ALBEDO = tone * mix(1.0, 0.25, smoothstep(0.72, 0.95, edge));
	BACKLIGHT = tone * 0.5;
	ROUGHNESS = 0.9;
}
