shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Heat haze (09 §8, desktop only): a camera-facing quad above the flame
// whose base sits at the origin, sized by haze_height and haze_width. It
// shows the screen behind it bent by scrolling noise; the bend fades to 0 at
// the quad's edges so the rim matches the background. It is drawn first
// among transparent things (render priority −1), so they stay on top.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise : repeat_enable, filter_linear;
uniform float strength = 0.01;
instance uniform float haze_height = 1.0;
instance uniform float haze_width = 0.5;

void vertex() {
	VERTEX.x *= haze_width;
	VERTEX.y *= haze_height;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]
	);
}

void fragment() {
	float mask = sin(UV.x * PI) * sin(UV.y * PI);
	vec2 n = texture(noise, UV * vec2(1.0, 0.5) + vec2(0.0, TIME * 0.6)).rg - 0.5;
	vec2 uv = clamp(SCREEN_UV + n * strength * mask, vec2(0.0), vec2(1.0));
	ALBEDO = textureLod(screen_tex, uv, 0.0).rgb;
	ALPHA = 1.0; // the bend is 0 at the rim, so the edge matches the background
}
