shader_type sky;
// The sky (08 §2.2): gradient from the colour ramp, the horizon warmed toward
// the sun, sun disc and halo, the moon lit from the sun's direction, and
// procedural stars with a milky band that turn about the celestial pole, and
// two cloud layers (high cirrus, low domain-warped cumulus) from tiling noise
// textures, drifting with the wind. The glow band (08 §2.6) is a soft band
// on the great circle through the zenith and the horizon at glow_azimuth.
// SkyDome sets each value as a prev_/next_ pair once per game minute; the
// shader blends them over blend_s real seconds from blend_t0 (shader TIME,
// measured by ShaderClock).

#include "res://shaders/common/sky_body.gdshaderinc"
