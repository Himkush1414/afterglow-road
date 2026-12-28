shader_type spatial;
// Rain further off than the single drops: upright rings around the camera
// with falling streaks on them. UV.x: once around, UV.y: height in metres,
// UV2.x: the ring's radius. Solid things in front hide it as they hide drops.
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;

#include "common/rain_roof.gdshaderinc"

global uniform float rain_intensity;
// How far a drop goes sideways (x, z) for each metre it falls.
uniform vec2 slant = vec2(0.0);
uniform float fall_ms = 9.0;
uniform float alpha = 0.3;
uniform float width_m = 0.012;
uniform float column_m = 0.11;
// Lowest and highest point of a ring, as a share of its radius.
uniform float low = -0.7;
uniform float high = 1.3;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

varying vec3 world;

void vertex() {
	VERTEX.xz -= slant * VERTEX.y;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (under_roof(world)) {
		discard;
	}
	float radius = UV2.x;
	float round_m = TAU * radius;
	float columns = floor(round_m / column_m);
	float pixel = fwidth(UV.y) + 0.0001;  // a metre is a metre both ways
	float wide = max(width_m, pixel * 1.2);
	float a = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		float x = UV.x * columns + float(layer) * 0.5;
		float id = mod(floor(x), columns) + float(layer) * 517.0 + radius * 31.0;
		float r = hash(vec2(id, 3.7));
		float gap = 2.2 + 2.6 * r;
		float y = (UV.y + TIME * fall_ms * (0.88 + 0.24 * r)) / gap + r * 17.0;
		float drop = hash(vec2(id, mod(floor(y), 251.0)));
		float len = (0.35 + 0.5 * drop) * (1.0 + radius * 0.03);
		float along = fract(y) * gap;
		float streak = smoothstep(0.0, len * 0.5, along) * (1.0 - smoothstep(len * 0.7, len, along));
		float off = abs(fract(x) - (0.25 + 0.5 * drop)) * column_m;
		a += streak * (1.0 - smoothstep(wide * 0.4, wide, off)) * step(drop, rain_intensity);
	}
	// thinner than a pixel: fainter instead
	a *= width_m / wide;
	float up = UV.y / radius;
	a *= smoothstep(low, low * 0.5, up) * (1.0 - smoothstep(high * 0.5, high, up));
	NORMAL = vec3(0.0, 0.0, 1.0);
	ALBEDO = vec3(0.8, 0.85, 0.9);
	ALPHA = min(a * alpha, 1.0);
}
