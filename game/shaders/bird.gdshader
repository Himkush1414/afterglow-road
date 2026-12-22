shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// A far bird: a dark shape against the sky whose wings beat and now and then
// glide. COLOR.r: how far out on the wing (0..1). INSTANCE_CUSTOM.r: phase
// of the beat, .g: its rate.

uniform vec3 colour : source_color = vec3(0.07, 0.07, 0.08);
uniform float beats_per_s = 2.6;
uniform float lift = 0.75;

void vertex() {
	float t = TIME * beats_per_s * INSTANCE_CUSTOM.g + INSTANCE_CUSTOM.r * 40.0;
	// Beats in bursts: gliding with the wings slightly raised in between.
	float burst = smoothstep(-0.25, 0.25, sin(t * 0.19 + INSTANCE_CUSTOM.r * 6.283));
	float inner = sin(t * 6.283) * burst + 0.2 * (1.0 - burst);
	float outer = sin(t * 6.283 - 0.9) * burst + 0.1 * (1.0 - burst);
	float span = abs(VERTEX.x);
	VERTEX.y += span * lift * mix(inner, outer, COLOR.r) * step(0.01, COLOR.r);
}

void fragment() {
	ALBEDO = colour;
}
