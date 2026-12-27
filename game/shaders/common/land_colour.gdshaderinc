// Leaf colours over the land: a tree takes the colour the map has at its
// foot, so near leaves, billboards and all distances agree. Set by
// LandColours from the world's crowns.bin.

// RGB sRGB colour, A how far it replaces the painted one.
global uniform sampler2D crown_map : filter_nearest, repeat_disable;
// x: side of the map in metres (0: no map), y: engine to map offset,
// z: mean linear brightness of painted leaves, w: how far in metres a tree
// may reach for its colour, so that borders mingle tree by tree.
global uniform vec4 crown_map_area;

// Linear colour and share for the tree standing at `foot` (engine x, z);
// `id`: a number per tree (0..1).
vec4 land_colour(vec2 foot, float id) {
	if (crown_map_area.x <= 0.0) {
		return vec4(0.0);
	}
	vec2 stray = (fract(id * vec2(61.0, 17.3)) - 0.5) * 2.0 * crown_map_area.w;
	vec4 c = textureLod(crown_map, (foot + stray + crown_map_area.y) / crown_map_area.x, 0.0);
	c.rgb = c.rgb * (c.rgb * (c.rgb * 0.305306011 + 0.682171111) + 0.012522878);
	return c;
}

// A painted leaf colour with the land's hue; its light and dark stay.
vec3 land_coloured(vec3 c, vec4 land) {
	float light = clamp(dot(c, vec3(0.2126, 0.7152, 0.0722)) / max(crown_map_area.z, 0.001), 0.25, 2.0);
	return mix(c, land.rgb * light, land.a);
}

// 1 on painted green, 0 on bark: billboards hold both in one picture.
float leaf_part(vec3 c) {
	return smoothstep(1.02, 1.22, c.g / max(c.r, 0.001));
}
