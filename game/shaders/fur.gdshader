shader_type spatial;
// The coat of an animal: vertex colour, broken up by hairs that run along the
// body. UV: x round the body part (0..1), y metres along it. The hairs fade
// out where they get finer than a pixel. The edge of the body is lighter, as
// light comes through the tips of the hairs there.

const vec2 HAIRS = vec2(90.0, 28.0);  // across, along per metre
const float STREAK = 0.35;
const float EDGE = 0.35;

float value(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), p - i);
	vec4 h = fract(sin(vec4(0.0, 127.1, 311.7, 438.8) + dot(i, vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec2 p = UV * HAIRS;
	float fine = 1.0 - smoothstep(0.4, 1.2, max(fwidth(p.x), fwidth(p.y)));
	float hair = mix(0.5, value(p + vec2(3.0 * value(p * 0.11), 0.0)), fine);
	float patches = value(UV * vec2(5.0, 4.0));
	c *= 1.0 + STREAK * (hair - 0.5) + 0.25 * (patches - 0.5);
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * (1.0 + EDGE * edge);
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
