shader_type spatial;
// Very large stone buildings (tools/assetgen/stonework.py). Their faces are few
// and large: the single stones, slates and boards are drawn here from the place
// on the face in metres, and fade into an even tone where they are too small
// to be seen. Old age: stains that run down, moss on what lies flat, ivy, the
// lowest courses of larger and darker stones.
// COLOR: kind (ashlar 0, rubble .1, plain .17, slate .3, wood .5, dark .7, paving .85,
// metal 1), a random number per piece, light, ivy. UV: metres along and up.
// UV2: height above the foot of the wall, how worn it is.

#include "res://shaders/common/area_look.gdshaderinc"

uniform bool textured = false;
uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_ah : source_color, filter_linear_mipmap, repeat_enable;
uniform bool mossy = false;
uniform vec3 base_color : source_color = vec3(0.45);
uniform float uv_m = 2.3;
uniform float wetness = 0.0;
instance uniform float moss : hint_range(0.0, 1.0) = 0.4;
instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform vec4 roof_tint : source_color = vec4(1.0);

// Where a great fire once struck this mesh: middle and size (m), size 0: none.
instance uniform vec4 burn_0 = vec4(0.0);
instance uniform vec4 burn_1 = vec4(0.0);
instance uniform vec4 burn_2 = vec4(0.0);
instance uniform vec4 burn_3 = vec4(0.0);
instance uniform vec4 burn_4 = vec4(0.0);
instance uniform vec4 burn_5 = vec4(0.0);

varying vec3 v_pos;
varying vec3 v_normal;
varying flat vec4 look;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
	look = area_look(MODEL_MATRIX[3].xz);
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

// Stones laid in courses: metres to the nearest joint (x, y), a number per
// stone, and on which side of its stone the point lies (-1..1).
void laid(vec2 at, float size, float wobble, out vec2 rim, out float own, out vec2 side) {
	float y = (at.y + 0.13 * size * sin(at.y * 2.1 / size) + wobble) / (0.66 * size);
	float row = floor(y);
	float wide = mix(0.95, 1.95, hash(vec2(row, 3.7))) * size;
	float x = (at.x + wobble) / wide + hash(vec2(row, 9.1)) * 7.0;
	float col = floor(x);
	vec2 f = vec2(fract(x), fract(y));
	rim = min(f, 1.0 - f) * vec2(wide, 0.66 * size);
	own = hash(vec2(col, row) + 0.5);
	side = f * 2.0 - 1.0;
}

// How much of the fire `b` is seen at `p`, 0..1.2: soot rises, so the mark is
// long upwards; `rag` tears its edge.
float burnt(vec4 b, vec3 p, float rag) {
	vec3 d = p - b.xyz;
	d.y *= d.y > 0.0 ? 0.5 : 1.25;
	return clamp(1.35 - length(d) / max(b.w, 0.01) - rag, 0.0, 1.2) * step(0.01, b.w);
}

void fragment() {
	vec3 n = normalize(v_normal);
	float kind = COLOR.r;
	float up = UV2.x;
	vec2 at = UV;
	float pixel = max(length(fwidth(UV)), 1e-4);
	vec4 a = textured ? texture(albedo_height, at / uv_m) : vec4(base_color, 0.5);
	vec4 d = textured ? texture(normal_rough_ao, at / uv_m) : vec4(0.5, 0.5, 0.9, 1.0);
	float broad = noise(at * 0.045 + COLOR.g * 9.0);
	float middle = noise(at * 0.31);
	vec3 color = a.rgb;
	float rough = d.b;
	float ao = d.a * COLOR.b;
	vec2 slant = d.rg - 0.5;
	float shine = 0.35;
	bool stone = false;
	if (kind < 0.2 || (kind > 0.8 && kind < 0.93)) {
		stone = true;
		float old = 1.0 - smoothstep(10.0, 13.0, up + broad * 4.0);
		float size = kind < 0.05 ? mix(1.0, 1.75, step(0.5, old)) : (kind < 0.2 ? 0.62 : 1.1);
		vec2 rim;
		vec2 side;
		float own;
		laid(at, size, (a.a - 0.5) * 0.09 + (kind > 0.05 ? (middle - 0.5) * 0.10 : 0.0), rim, own, side);
		float near = min(rim.x, rim.y);
		float seen = (1.0 - smoothstep(0.10, 0.42, pixel)) * (kind > 0.13 && kind < 0.2 ? 0.0 : 1.0);
		float joint = step(0.001, seen) * (1.0 - smoothstep(0.012, 0.05 + pixel, near)) * 0.05 / (0.05 + pixel);
		// warm grey stone; every block its own, some much darker, repairs lighter
		vec3 warm = mix(vec3(0.86, 0.86, 0.88), vec3(1.24, 1.12, 0.92), fract(own * 7.13));
		float shade = mix(0.76, 1.18, own) * (own > 0.93 ? 0.72 : 1.0);
		vec3 blocks = a.rgb * warm * shade;
		vec3 even = a.rgb * vec3(1.05, 0.99, 0.90) * 0.96;
		color = mix(even, blocks, seen) * mix(1.24, 0.86, old);
		color *= mix(0.82, 1.2, broad) * mix(0.9, 1.1, middle);
		color = mix(color, vec3(0.075, 0.068, 0.058), joint * mix(0.6, 0.85, UV2.y));
		ao *= 1.0 - 0.55 * joint;
		// worn edges, and stones that stand out a little or lie deeper
		vec2 edge = step(rim, vec2(0.09)) * sign(side) * (1.0 - rim / 0.09);
		slant += (edge * 0.55 + (vec2(hash(vec2(own, 1.0)), hash(vec2(own, 2.0))) - 0.5) * 0.16 * UV2.y) * seen;
		rough = mix(rough, 0.93, 0.4);
	} else if (kind < 0.4) { // slates in rows, each a little different, lichen on some
		float row = floor(at.y / 0.34);
		float x = at.x / 0.42 + 0.5 * mod(row, 2.0);
		vec2 f = vec2(fract(x), fract(at.y / 0.34));
		float own = hash(vec2(floor(x), row));
		float seen = 1.0 - smoothstep(0.05, 0.3, pixel);
		float line = max(1.0 - smoothstep(0.0, 0.10, f.y), 1.0 - smoothstep(0.02, 0.07, min(f.x, 1.0 - f.x)));
		color = mix(vec3(0.040, 0.046, 0.058), vec3(0.105, 0.112, 0.128), mix(0.5, own, seen)) * mix(0.7, 1.25, a.a);
		color *= 1.0 - 0.6 * line * seen;
		color = mix(color, vec3(0.135, 0.135, 0.09), 0.55 * smoothstep(0.60, 0.80, middle * 0.55 + noise(at * 1.9) * 0.4));
		slant = slant * 0.5 + vec2(0.0, 0.18 * (own - 0.3)) * seen;
		rough = 0.74;
		shine = 0.3;
	} else if (kind < 0.6) { // old boards and beams
		float board = floor(at.x / 0.34);
		float grain = noise(vec2(at.x * 40.0, at.y * 1.6 + board * 7.0));
		float gap = 1.0 - smoothstep(0.0, 0.05, min(fract(at.x / 0.34), 1.0 - fract(at.x / 0.34)));
		color = mix(vec3(0.085, 0.06, 0.042), vec3(0.24, 0.20, 0.16), 0.2 + 0.6 * hash(vec2(board, COLOR.g))) * mix(0.55, 1.2, grain);
		color *= 1.0 - 0.7 * gap * (1.0 - smoothstep(0.03, 0.15, pixel));
		slant *= 0.3;
		rough = 0.86;
	} else if (kind < 0.8) { // the dark behind windows: old panes in lead, many gone
		vec2 g = vec2(at.x + at.y, at.x - at.y) / 0.42;
		vec2 f = abs(fract(g) - 0.5);
		float lead = smoothstep(0.42, 0.48, max(f.x, f.y)) * (1.0 - smoothstep(0.04, 0.2, pixel));
		float gone = step(0.42, hash(floor(g) + COLOR.g * 31.0));
		color = mix(vec3(0.012, 0.014, 0.018), vec3(0.035, 0.045, 0.05), 1.0 - gone);
		color = mix(color, vec3(0.05, 0.048, 0.045), lead);
		slant = (vec2(hash(floor(g)), hash(floor(g) + 5.0)) - 0.5) * 0.12 * (1.0 - gone);
		rough = mix(0.38, 0.95, gone);
		shine = mix(0.45, 0.05, gone);
		ao = 0.55;
	} else { // iron
		color = mix(vec3(0.06, 0.05, 0.045), vec3(0.19, 0.095, 0.05), middle) * mix(0.7, 1.2, a.a);
		rough = 0.8;
	}
	vec3 own_tint = kind > 0.2 && kind < 0.4 ? roof_tint.rgb : tint.rgb;
	float leaves = 0.0;
	if (stone) {
		// rain runs down in dark streaks, earth and damp at the foot, bleached above
		float streak = smoothstep(0.5, 0.85, noise(vec2(at.x * 0.75, at.y * 0.035 + COLOR.g * 3.0)) * 0.7 + noise(vec2(at.x * 2.7, at.y * 0.09)) * 0.4);
		color *= 1.0 - 0.42 * streak * (1.0 - abs(n.y));
		float damp = 1.0 - smoothstep(0.0, 5.0, up + (a.a - 0.5) * 2.0 - broad * 3.0);
		color = mix(color, color * vec3(0.52, 0.60, 0.44), damp * (1.0 - abs(n.y)));
	}
	if (mossy && kind < 0.93 && !(kind > 0.6 && kind < 0.8)) {
		float seat = smoothstep(0.3, 0.8, n.y) * (kind < 0.4 && kind > 0.2 ? 0.45 : 1.0);
		float grows = smoothstep(0.0, 0.25, seat * moss * 1.7 - noise(v_pos.xz * 0.7) * 0.6 - a.a * 0.35);
		vec3 bed = texture(moss_ah, v_pos.xz / 1.7).rgb;
		color = mix(color, bed * 0.9, grows * 0.88);
		rough = mix(rough, 0.95, grows);
		if (COLOR.a > 0.004 && stone) { // ivy climbs the wall in tongues
			float tongue = noise(vec2(at.x * 0.13, 1.0 + COLOR.g)) * 0.7 + noise(vec2(at.x * 0.5, at.y * 0.13)) * 0.42 + noise(at * 1.1) * 0.22;
			float thick = COLOR.a * 1.85 - tongue - 0.012 * up;
			float fine = 1.0 - smoothstep(0.02, 0.12, pixel);
			// the leaf on top here: hanging, pointed, each turned its own way
			float leaf = 0.5;
			float best = 9.0;
			vec2 turn = vec2(0.0);
			vec2 cell = floor(at / 0.15);
			for (int i = -1; i <= 1; i++) {
				for (int k = -1; k <= 1; k++) {
					vec2 c = cell + vec2(float(i), float(k));
					vec2 who = vec2(hash(c), hash(c + 17.3));
					vec2 q = at / 0.15 - c - who;
					float a2 = (who.y - 0.5) * 1.9;
					q = vec2(q.x * cos(a2) + q.y * sin(a2), q.y * cos(a2) - q.x * sin(a2));
					float shape = length(q * vec2(1.25 - 0.5 * q.y, 0.95)) + hash(c + 3.1) * 0.35;
					if (shape < best) {
						best = shape;
						leaf = who.x;
						turn = q;
					}
				}
			}
			leaves = smoothstep(0.0, 0.05 + 0.1 * (1.0 - fine), thick + (0.34 - best * 0.5) * 0.35 * fine);
			vec3 green = mix(vec3(0.022, 0.044, 0.014), vec3(0.070, 0.112, 0.030), mix(0.42, leaf, fine) * 0.75 + middle * 0.35);
			green = mix(green, vec3(0.115, 0.085, 0.030), 0.55 * step(0.93, leaf) * fine);
			green *= mix(0.72, clamp(1.35 - best * 0.95, 0.25, 1.2) * (1.0 + 0.25 * (1.0 - smoothstep(0.0, 0.07, abs(turn.x)))), fine);
			color = mix(color, green, leaves);
			slant = mix(slant, ((vec2(leaf, fract(leaf * 7.7)) - 0.5) * 0.9 + turn * 0.4) * fine, leaves);
			ao = mix(ao, COLOR.b * mix(0.8, 0.55 + 0.5 * leaf, fine), leaves);
			rough = mix(rough, 0.62, leaves);
		}
	}
	if (burn_0.w > 0.0) {
		float rag = noise(vec2(at.x * 0.42, at.y * 0.11) + COLOR.g) * 0.55 + noise(at * 1.3) * 0.22 + 0.12 * a.a;
		float fire = max(max(burnt(burn_0, v_pos, rag), burnt(burn_1, v_pos, rag)), max(burnt(burn_2, v_pos, rag), burnt(burn_3, v_pos, rag)));
		fire = max(fire, max(burnt(burn_4, v_pos, rag), burnt(burn_5, v_pos, rag)));
		// at the rim the heat has turned the stone red, inside lies soot, and
		// in the very middle the stone is split and pale
		float red = smoothstep(0.0, 0.16, fire) * (1.0 - smoothstep(0.16, 0.42, fire));
		float soot = smoothstep(0.08, 0.5, fire);
		float split = smoothstep(0.72, 0.95, fire) * smoothstep(0.52, 0.72, noise(at * 0.9 + 7.0));
		color = mix(color, color * vec3(1.18, 0.74, 0.60), 0.75 * red);
		color = mix(color, color * 0.16 + vec3(0.010, 0.009, 0.009), 0.93 * soot);
		color = mix(color, vec3(0.20, 0.175, 0.16) * mix(0.7, 1.2, a.a), 0.6 * split);
		rough = mix(rough, 0.97, soot);
		leaves *= 1.0 - soot;
	}
	vec3 side_way = abs(n.y) < 0.92 ? normalize(cross(vec3(0.0, 1.0, 0.0), n)) : vec3(1.0, 0.0, 0.0);
	vec3 up_way = cross(n, side_way);
	vec3 bent = normalize(n + side_way * slant.x * 1.1 - up_way * slant.y * 1.1);
	float soak = wetness * clamp(0.45 + n.y, 0.0, 1.0);
	ALBEDO = looked(color * own_tint, look) * mix(1.0, 0.55, soak);
	ROUGHNESS = mix(rough, 0.3, soak * (1.0 - 0.6 * leaves));
	SPECULAR = shine;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(FRONT_FACING ? bent : -bent, 0.0)).xyz);
}
