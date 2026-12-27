shader_type canvas_item;
// Seen through one's own eyes on waking: heavy lids, a blurred picture and a
// flash of light.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
// 0: closed, 1: wide open.
uniform float open = 1.0;
// 0: sharp, 1: only soft shapes.
uniform float blur = 0.0;
uniform float glow = 0.0;
uniform vec3 glow_colour : source_color = vec3(1.0, 0.93, 0.78);
// Where the light comes from on the screen.
uniform vec2 glow_at = vec2(0.6, 0.35);

void fragment() {
	float level = blur * 4.5;
	vec2 px = SCREEN_PIXEL_SIZE * exp2(level) * 0.6;
	vec3 c = textureLod(screen_tex, SCREEN_UV, level).rgb * 0.4;
	c += textureLod(screen_tex, SCREEN_UV + vec2(px.x, px.y), level).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, px.y), level).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(px.x, -px.y), level).rgb * 0.15;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, -px.y), level).rgb * 0.15;
	float near = 1.0 - smoothstep(0.0, 0.9, distance(UV, glow_at));
	c = mix(c, glow_colour, clamp(glow * (0.45 + 0.9 * near), 0.0, 1.0));
	vec2 p = UV - 0.5;
	float edge = open * 0.98 * (1.0 - 0.42 * pow(abs(p.x) * 2.0, 2.0));
	float soft = 0.05 + 0.10 * (1.0 - open);
	float lid = smoothstep(edge - soft, edge + 0.01, abs(p.y));
	// daylight shines dark red through closed lids
	vec3 skin = vec3(0.05, 0.012, 0.008) * smoothstep(0.75, 0.0, length(p));
	COLOR = vec4(mix(c, skin, lid * (1.0 - step(0.999, open))), 1.0);
}
