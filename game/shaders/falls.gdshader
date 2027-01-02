shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled, diffuse_lambert_wrap, specular_schlick_ggx;
// Falling water, and with `pool` the foam where it lands. UV: metres across
// and along (pool: metres from the middle). COLOR.r: 0 at the sides, 1 in the
// middle; COLOR.g: how far down, 0 at the crest, 1 at the foot; COLOR.b: wet,
// 0 on rock that stands out of the water; COLOR.a: how hard it lands here.

uniform bool pool = false;
uniform vec3 water : source_color = vec3(0.13, 0.33, 0.41);
uniform vec3 foam : source_color = vec3(0.80, 0.87, 0.91);
// Metres a second at the foot of the fall.
uniform float speed = 5.0;
uniform float radius = 3.0;
// How much coarser than natural the strands of a high fall are.
uniform float grain = 1.0;
// Sheets one behind the other do not show the same strands: metres aside.
uniform float shift = 0.0;
// A sheet behind another: darker, it stands in its shade.
uniform bool back = false;
// More water than there is rock below to see: 0..1.
uniform float full : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec2 hash2(vec2 p) {
	return vec2(hash(p), hash(p + 17.3));
}

float value(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float cloud(vec2 p) {
	return value(p) * 0.5 + value(p * 2.1 + 7.1) * 0.3 + value(p * 4.3 + 3.7) * 0.2;
}

// Distance to the nearest edge between cells: the walls of bubbles.
float walls(vec2 p, float time) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = 9.0;
	float b = 9.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = vec2(float(x), float(y));
			vec2 h = hash2(i + c);
			vec2 d = c + 0.5 + 0.4 * sin(time + 6.28 * h) - f;
			float l = dot(d, d);
			b = l < a ? a : min(b, l);
			a = min(a, l);
		}
	}
	return sqrt(b) - sqrt(a);
}

void fragment() {
	float white;
	float thick;
	float shade = 1.0;
	vec2 tilt = vec2(0.0);
	if (pool) {
		// Foam wells up where the water lands, streams away from there and thins
		// out into a lace of bubbles.
		float r = length(UV);
		vec2 away = UV / max(r, 1e-3);
		float near = 1.0 - smoothstep(0.05, 1.0, r / radius);
		// two turns of the same pattern carried outward, one fading into the other
		float turn = TIME * 0.45;
		float a = fract(turn);
		float b = fract(turn + 0.5);
		float fade = abs(2.0 * a - 1.0);
		vec2 pa = UV / grain - away * a * 1.4 + floor(turn) * 3.7;
		vec2 pb = UV / grain - away * b * 1.4 + floor(turn + 0.5) * 3.7 + 11.3;
		float lace = mix(walls(pa * 2.2 + cloud(pa * 1.5) * 1.3, TIME * 0.8), walls(pb * 2.2 + cloud(pb * 1.5) * 1.3, TIME * 0.8), fade);
		float fine = mix(walls(pa * 6.0, TIME), walls(pb * 6.0, TIME), fade);
		float heap = mix(cloud(pa * 1.3), cloud(pb * 1.3), fade);
		float body = smoothstep(0.62, 0.15, heap - near * 0.75 + 0.35);
		float net = (1.0 - smoothstep(0.02, 0.20, lace)) * 0.8 + (1.0 - smoothstep(0.02, 0.25, fine)) * 0.35;
		thick = clamp(body * (0.55 + 0.6 * near) + net * smoothstep(0.0, 0.45, near) * smoothstep(0.25, 0.6, heap + near * 0.5), 0.0, 1.0);
		thick *= smoothstep(0.0, 0.25, near);
		shade = 0.55 + 0.45 * smoothstep(0.25, 0.75, heap) * (0.75 + 0.25 * smoothstep(0.0, 0.4, fine));
		tilt = vec2(heap - 0.5, fine - 0.3) * 0.7;
		white = 1.0;
	} else {
		// A lump of water keeps its place among the others while it falls, so the
		// pattern is laid out by the time it has fallen: it runs ever faster and
		// draws out into long strands by itself.
		float wet = COLOR.b;
		float hit = COLOR.a;
		float g = grain * grain;
		float gone = sqrt(2.0 * (UV.y + 0.12 * g) / 9.8 / g);
		float across = (UV.x + shift) / grain;
		float way = gone - TIME / grain;
		float sway = (value(vec2(across * 1.3, way * 2.0)) - 0.5) * 0.5 * gone;
		float x = across + sway;
		float tongues = value(vec2(x * 1.1 + 3.0, way * 2.2));
		float strands = value(vec2(x * 4.2, way * 4.5)) * 0.6 + value(vec2(x * 9.5 + 5.0, way * 7.0)) * 0.4;
		float threads = value(vec2(x * 24.0, way * 9.0)) * 0.55 + value(vec2(x * 53.0 + 1.0, way * 15.0)) * 0.45;
		float drops = value(vec2(x * 30.0, way * 46.0));
		float body = tongues * 0.36 + strands * 0.40 + threads * 0.24;
		float age = smoothstep(0.0, 1.0, gone * 0.95);  // torn open the longer it falls
		float side = smoothstep(0.0, 0.5, COLOR.r + (strands - 0.5) * 0.5);
		// Where it strikes the rock it bursts.
		float burst = hit * smoothstep(0.3, 0.75, strands * 0.5 + drops * 0.5 + hit * 0.35);
		float open = mix(0.16, mix(0.50, 0.38, full), age) + (1.0 - side) * 0.35 - hit * 0.15;
		float cover = smoothstep(open - 0.06, open + 0.20, body + (drops - 0.5) * 0.20 * age);
		white = smoothstep(0.38, 0.80, body + 0.12 * age) * smoothstep(0.02, 0.42, gone + strands * 0.25 - 0.10);
		white = clamp(max(white, burst), 0.0, 1.0);
		thick = cover * mix(0.34, 0.93, white) * smoothstep(0.0, 0.18, side + 0.05);
		thick = max(thick, burst * 0.9 * side);
		thick *= smoothstep(0.0, 0.05, COLOR.g);  // it leaves the stream unseen
		thick *= smoothstep(0.15, 0.7, wet + (threads - 0.5) * 0.5);  // it parts round what stands in it
		shade = mix(0.30, 1.0, smoothstep(0.25, 0.72, strands * 0.55 + threads * 0.45)) * mix(1.0, 1.15, burst);
		shade *= back ? 0.72 : 1.0;
		tilt = vec2(strands - 0.5, threads - 0.5) * 1.3;
	}
	ALBEDO = mix(water, foam * shade, white);
	NORMAL = normalize(NORMAL + vec3(tilt * 0.9, 0.0));
	ROUGHNESS = mix(0.10, 0.75, white);
	SPECULAR = 0.45;
	BACKLIGHT = foam * 0.10 * shade;
	ALPHA = clamp(thick, 0.0, 1.0);
}
