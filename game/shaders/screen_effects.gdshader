shader_type canvas_item;
// Vitals screen effects (13 §3): desaturated edges, a dark vignette for the
// blink and a red vignette, each 0..1 and strongest at the screen corners.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float desat = 0.0;
uniform float dark = 0.0;
uniform float red = 0.0;
uniform vec3 red_colour = vec3(0.55, 0.04, 0.03);

void fragment() {
	float r = length(SCREEN_UV - 0.5) * 1.41421;  // 0 centre, 1 corners
	float edge = smoothstep(0.3, 1.0, r);
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(grey), desat * edge);
	c = mix(c, red_colour, red * edge);
	c *= 1.0 - dark * smoothstep(0.0, 0.8, r);
	COLOR = vec4(c, 1.0);
}
