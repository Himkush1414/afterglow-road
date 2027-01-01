// How strong the colours of a stretch of land are (AreaLooks, "area_looks"
// tuning): a coarse map over the land, read by the ground, the plants and the
// far trees, so that near and far agree. Channels, each times two (0.5 = as
// painted): r light and g colour of greens, b light and a colour of the rest.

global uniform sampler2D area_look_map : filter_linear, repeat_disable;
// x: side of the map in metres (0: no looks), y: engine metres to metres
// from the corner of the map.
global uniform vec2 area_look_area;
// The most of each channel there can be now (SkyDome): eyes see little colour
// by night, so the gayest wood is calm then.
global uniform vec4 area_look_most;

// The look at engine x and z.
vec4 area_look(vec2 at) {
	if (area_look_area.x <= 0.0) {
		return min(vec4(1.0), area_look_most);
	}
	return min(textureLod(area_look_map, (at + area_look_area.y) / area_look_area.x, 0.0) * 2.0, area_look_most);
}

// The linear colour `c` as it looks there.
vec3 looked(vec3 c, vec4 look) {
	float green = smoothstep(1.0, 1.25, c.g / max(max(c.r, c.b), 0.001));
	vec2 by = mix(look.ba, look.rg, green);
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return max(mix(vec3(grey), c, by.y), vec3(0.0)) * by.x;
}
