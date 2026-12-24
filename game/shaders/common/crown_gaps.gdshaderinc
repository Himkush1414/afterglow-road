// Gaps through which the sun reaches the ground under a crown. Only the
// shadow pass uses them: a gap runs along the light through the whole crown,
// so its light arrives as a round fleck, as the sun's own image does. The
// leaves themselves are drawn without holes.
// x: one gap at most per square of this side in metres (0: none),
// y: how many of the squares have one (0..1).
global uniform vec2 crown_gaps;

// `at`: metres from the tree's foot in the plane across the light, `id`: a
// number per tree (0..1). True inside a gap.
bool in_crown_gap(vec2 at, float id) {
	if (crown_gaps.x <= 0.0) {
		return false;
	}
	vec2 p = at / crown_gaps.x;
	vec2 cell = floor(p);
	vec3 h = fract(sin(vec3(
			dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9))) + id * 61.0) * 43758.5453);
	if (h.z > crown_gaps.y) {
		return false;
	}
	// anywhere in the square, but never over its side
	float r = mix(0.14, 0.42, fract(h.z * 91.7));
	return distance(p - cell, mix(vec2(r), vec2(1.0 - r), h.xy)) < r;
}
