// Gaps through which the sun reaches the ground under a crown. Only the
// shadow pass uses them: a gap runs along the light through the whole crown,
// so its light arrives as a soft fleck of round images of the sun. The
// leaves themselves are drawn without holes.
// x: one gap at most per square of this side in metres (0: none),
// y: how many of the squares have one (0..1).
global uniform vec2 crown_gaps;
// Width of the half shadow around a fleck (m), and its grains per metre.
const float CROWN_RIM_M = 0.16;
const float CROWN_GRAINS = 40.0;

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
	float r = mix(0.17, 0.5, fract(h.z * 91.7));
	vec2 off = (p - cell - mix(vec2(r), vec2(1.0 - r), h.xy)) / r;
	// Three images of the sun that overlap, not one disc, ...
	float turn = h.x * 6.2832;
	vec2 a = vec2(cos(turn), sin(turn));
	vec2 b = vec2(cos(turn + 1.6 + h.y * 2.6), sin(turn + 1.6 + h.y * 2.6));
	float edge = min(length(off) - 0.62, min(length(off - 0.52 * a) - 0.46, length(off + 0.6 * b) - 0.38));
	// ... that fade out: a share of the light passes near the edge, in grains
	// that stay in place and that the filter of the shadow blends.
	vec2 grain = floor(at * CROWN_GRAINS);
	float pass = fract(sin(dot(grain, vec2(12.9898, 78.233))) * 43758.5453);
	return edge * r * crown_gaps.x < CROWN_RIM_M * (pass - 0.75);
}
