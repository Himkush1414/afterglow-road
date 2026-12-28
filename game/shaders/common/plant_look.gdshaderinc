// How leaves, needles and ground plants take the light, shared by the tree,
// far tree and ground cover shaders. The global is set by TreeShading from
// the `trees` tuning: x colour saturation (1 = as painted), y brightness,
// z share of the light that shines through, w how much the surface mirrors
// (0.5 = plastic: the sky would turn sunlit leaves white).

global uniform vec4 plant_look;
// How much darker the leaves deep inside a crown are than the outer ones
// (0 = all alike). The outer ones get a little lighter, so that the crown as
// a whole keeps its brightness.
global uniform float plant_crown_depth;
// 0 by day, 1 in the dark (SkyDome). An eye used to the dark does not see
// pale leaves and petals shine: the paler, the more of their light is lost.
global uniform float plant_night;

// Brightness of a leaf whose baked openness is `open` (about 0.45 deep
// inside the crown, 1 at its outside).
float crown_shade(float open) {
	return mix(1.0 - plant_crown_depth, 1.0 + 0.4 * plant_crown_depth, smoothstep(0.45, 1.0, open));
}

vec3 plant_colour(vec3 c) {
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	vec3 day = max(mix(vec3(grey), c, plant_look.x), vec3(0.0)) * plant_look.y;
	return day * mix(1.0, 0.85 / (1.0 + 6.0 * max(day.r, max(day.g, day.b))), plant_night);
}
