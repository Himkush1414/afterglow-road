// Gaps through which the sun reaches the ground under a crown. Only the
// shadow pass uses them: a gap runs along the light through the whole crown,
// so its light arrives as a soft fleck of round images of the sun. The
// leaves themselves are drawn without holes.
// x: one gap at most per square of this side in metres (0: none),
// y: how many of the squares have one (0..1).
global uniform vec2 crown_gaps;
// Where the gaps are, drawn once by CrownGaps: leaves overlap many times in
// the shadow map, so a pixel may cost one look here and no more.
global uniform sampler2D crown_gap_tex : filter_nearest, repeat_enable;
// Squares along one side of the texture (CrownGaps.CELLS).
const float GAP_CELLS = 8.0;

// `at`: metres from the tree's foot in the plane across the light, `id`: a
// number per tree (0..1). True inside a gap.
bool in_crown_gap(vec2 at, float id) {
	if (crown_gaps.x <= 0.0) {
		return false;
	}
	vec2 uv = at / (crown_gaps.x * GAP_CELLS) + fract(id * vec2(61.0, 17.3));
	return textureLod(crown_gap_tex, uv, 0.0).r > 0.5;
}
