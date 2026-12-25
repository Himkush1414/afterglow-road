shader_type spatial;
render_mode cull_disabled, specular_disabled;
// A small bird on the ground or in flight, looking along -Z, its feet at 0.
// COLOR.r: how far out on the wing (0: not a wing), COLOR.g: which part (0
// back, 0.25 breast, 0.5 cap, 0.75 beak and legs), COLOR.b: 1 on the legs.
// INSTANCE_CUSTOM: r phase, g which of the colours, b 1 in flight and 0 on
// the ground, a how far the head is down to peck (0..1).

uniform vec3 backs[4] : source_color;
uniform vec3 breasts[4] : source_color;
uniform vec3 caps[4] : source_color;
uniform float beats_per_s = 11.0;

varying flat int kind;
varying vec2 part;

void vertex() {
	kind = int(INSTANCE_CUSTOM.g * 3.99);
	part = vec2(COLOR.g, COLOR.r);
	float flying = INSTANCE_CUSTOM.b;
	if (COLOR.r > 0.0) {
		float side = sign(VERTEX.x);
		float out_m = abs(VERTEX.x);
		// folded: laid back along the body, the tip over the tail
		vec3 folded = vec3(side * (0.027 - 0.016 * COLOR.r), VERTEX.y - VERTEX.z * 0.55, -0.03 + out_m * 0.72);
		float t = TIME * beats_per_s + INSTANCE_CUSTOM.r * 7.0;
		// they beat in bursts and close the wings for a moment in between
		float burst = smoothstep(-0.97, -0.8, sin(t * 0.9));
		float up = sin(t * TAU - COLOR.r * 0.8) * 0.95 + 0.2;
		vec3 spread = vec3(side * out_m * cos(up), VERTEX.y + out_m * sin(up), VERTEX.z);
		VERTEX = mix(folded, spread, flying * burst);
	}
	// the legs are drawn up in flight
	VERTEX.y = mix(VERTEX.y, max(VERTEX.y, 0.045), COLOR.b * flying);
	// pecking: the body tips over the feet
	float a = INSTANCE_CUSTOM.a * 0.95 * (1.0 - COLOR.b);
	vec2 yz = vec2(VERTEX.y - 0.04, VERTEX.z);
	VERTEX.yz = vec2(yz.x * cos(a) + yz.y * sin(a), yz.y * cos(a) - yz.x * sin(a)) + vec2(0.04, 0.0);
	NORMAL.yz = vec2(NORMAL.y * cos(a) + NORMAL.z * sin(a), NORMAL.z * cos(a) - NORMAL.y * sin(a));
}

void fragment() {
	vec3 c = backs[kind];
	if (part.x > 0.62) {
		c = vec3(0.09, 0.075, 0.06);
	} else if (part.x > 0.37) {
		c = caps[kind];
	} else if (part.x > 0.12) {
		c = breasts[kind];
	}
	// a pale bar on the wing, dark flight feathers behind it
	c = mix(c, c * 0.45, smoothstep(0.45, 0.6, part.y));
	c = mix(c, vec3(0.75, 0.72, 0.64), smoothstep(0.3, 0.34, part.y) * smoothstep(0.44, 0.4, part.y));
	ALBEDO = c;
	ROUGHNESS = 0.85;
}
