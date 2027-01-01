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

// Where the sun is, at night the brightest planet (xyz, world), and how freely
// it shines (w, 0..1; SkyDome).
global uniform vec4 plant_sun;
// Light of the sun (linear colour times energy).
global uniform vec3 plant_sun_light;
// What a leaf lets through is yellower than what it throws back.
const vec3 LEAF_THROUGH = vec3(1.18, 1.10, 0.45);

// Light through a leaf: most of it goes straight on, so that leaves between
// the eye and the sun glow. `view`: from the leaf to the eye (world).
vec3 leaf_through(vec3 c, vec3 view) {
	float into = max(dot(-view, plant_sun.xyz), 0.0);
	float glow = plant_sun.w * into * into * into;
	return c * plant_look.z * mix(vec3(1.0), LEAF_THROUGH * 1.9, glow);
}

// The same light in the outer leaves of a crown, which lie in the shadow of
// their own tree and would be black: strongest at the rim, where few leaves lie
// behind one another. `open`: how far outside the leaf is (0..1); `facing`: how
// much the crown there turns to the eye.
vec3 leaf_glow(vec3 c, vec3 view, float open, float facing) {
	float into = max(dot(-view, plant_sun.xyz), 0.0);
	float outer = smoothstep(0.5, 0.95, open) * mix(1.0, 0.18, smoothstep(0.1, 0.8, abs(facing)));
	return c * LEAF_THROUGH * plant_sun_light * (plant_sun.w * plant_look.z * 1.1 * into * into * into * outer);
}

vec3 plant_colour(vec3 c) {
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	vec3 day = max(mix(vec3(grey), c, plant_look.x), vec3(0.0)) * plant_look.y;
	return day * mix(1.0, 1.15 / (1.0 + 6.0 * max(day.r, max(day.g, day.b))), plant_night);
}
