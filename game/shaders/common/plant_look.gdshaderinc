// How leaves, needles and ground plants take the light, shared by the tree,
// far tree and ground cover shaders. The global is set by TreeShading from
// the `trees` tuning: x colour saturation (1 = as painted), y brightness,
// z share of the light that shines through, w how much the surface mirrors
// (0.5 = plastic: the sky would turn sunlit leaves white).

global uniform vec4 plant_look;

vec3 plant_colour(vec3 c) {
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return max(mix(vec3(grey), c, plant_look.x), vec3(0.0)) * plant_look.y;
}
