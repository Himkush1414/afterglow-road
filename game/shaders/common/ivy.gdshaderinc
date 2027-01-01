// Ivy on a wall, drawn as single leaves from near and as an even green from far.
// Needs hash(vec2) of the shader.

// How much of the place `at` (metres along and up) is leaves, 0..1, where it
// grows `thick`; `pixel`: metres a pixel covers, `middle`: a slow noise.
// `turned`: how the leaf leans (x, y) and its own shade (z).
float ivy(vec2 at, float pixel, float thick, float middle, out vec3 colour, out vec3 turned) {
	float fine = 1.0 - smoothstep(0.02, 0.12, pixel);
	// the leaf on top here: hanging, pointed, each turned its own way
	float leaf = 0.5;
	float best = 9.0;
	vec2 turn = vec2(0.0);
	vec2 cell = floor(at / 0.15);
	for (int i = -1; i <= 1; i++) {
		for (int k = -1; k <= 1; k++) {
			vec2 c = cell + vec2(float(i), float(k));
			vec2 who = vec2(hash(c), hash(c + 17.3));
			vec2 q = at / 0.15 - c - who;
			float a = (who.y - 0.5) * 1.9;
			q = vec2(q.x * cos(a) + q.y * sin(a), q.y * cos(a) - q.x * sin(a));
			float shape = length(q * vec2(1.25 - 0.5 * q.y, 0.95)) + hash(c + 3.1) * 0.35;
			if (shape < best) {
				best = shape;
				leaf = who.x;
				turn = q;
			}
		}
	}
	vec3 green = mix(vec3(0.022, 0.044, 0.014), vec3(0.070, 0.112, 0.030), mix(0.42, leaf, fine) * 0.75 + middle * 0.35);
	green = mix(green, vec3(0.115, 0.085, 0.030), 0.55 * step(0.93, leaf) * fine);
	colour = green * mix(0.72, clamp(1.35 - best * 0.95, 0.25, 1.2) * (1.0 + 0.25 * (1.0 - smoothstep(0.0, 0.07, abs(turn.x)))), fine);
	turned = vec3(((vec2(leaf, fract(leaf * 7.7)) - 0.5) * 0.9 + turn * 0.4) * fine, mix(0.8, 0.55 + 0.5 * leaf, fine));
	return smoothstep(0.0, 0.05 + 0.1 * (1.0 - fine), thick + (0.34 - best * 0.5) * 0.35 * fine);
}
