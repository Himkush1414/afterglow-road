shader_type canvas_item;
// Vitals screen effects (13 §3): desaturated edges, a dark vignette for the
// blink and a red vignette, each 0..1 and strongest at the screen corners; and
// smoke in the air: slow drifting veils over the whole view.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float desat = 0.0;
uniform float dark = 0.0;
uniform float red = 0.0;
uniform float haze = 0.0;
uniform vec3 red_colour = vec3(0.55, 0.04, 0.03);
uniform vec3 haze_colour = vec3(0.42, 0.40, 0.37);

float veil(vec2 p) {
	return 0.5 + 0.25 * sin(p.x * 3.1 + 1.7 * sin(p.y * 2.3)) + 0.25 * sin(p.y * 2.7 - 1.3 * sin(p.x * 1.9));
}

void fragment() {
	float r = length(SCREEN_UV - 0.5) * 1.41421;  // 0 centre, 1 corners
	float edge = smoothstep(0.3, 1.0, r);
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(grey), desat * edge);
	if (haze > 0.0) {
		vec2 p = SCREEN_UV * vec2(2.2, 1.4) + vec2(TIME * 0.05, TIME * 0.09);
		float thick = mix(0.45, 0.72, veil(p + 0.4 * veil(p * 2.1)));
		float bright = 0.35 + 0.65 * dot(c, vec3(0.333));  // no glow in the dark
		c = mix(c, haze_colour * bright, haze * thick);
	}
	c = mix(c, red_colour, red * edge);
	c *= 1.0 - dark * smoothstep(0.0, 0.8, r);
	COLOR = vec4(c, 1.0);
}
