// The roof a very big crown makes over the ground: no drop is drawn below it.
// Set by Rain to the roof nearest to the eye: x and z of its middle, its
// radius (0 = none near) and the height of its top, engine metres.
global uniform vec4 rain_roof;

// True where `at` (engine metres) lies below the roof. Its rim is lobed like
// a crown.
bool under_roof(vec3 at) {
	vec2 d = at.xz - rain_roof.xy;
	float around = atan(d.y, d.x);
	float rim = rain_roof.z * (0.97 + 0.03 * sin(around * 5.0) + 0.02 * sin(around * 11.0 + 1.7));
	return at.y < rain_roof.w && dot(d, d) < rim * rim;
}

// How much of the rain reaches the ground `at`: none below the roof, all of it
// a few metres outside.
float rained_on(vec3 at) {
	float off = length(at.xz - rain_roof.xy) - rain_roof.z;
	return at.y < rain_roof.w && rain_roof.z > 0.0 ? smoothstep(-2.0, 2.0, off) : 1.0;
}
