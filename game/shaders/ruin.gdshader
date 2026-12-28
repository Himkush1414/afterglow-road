shader_type spatial;
render_mode world_vertex_coords;
// Ruined houses and field walls (tools/assetgen/ruins.py): single stones with
// joints between them, weathered wood, tiles and floor slabs, moss on what
// lies flat and near the ground.
// COLOR: kind (stone 0, wood .25, tile .5, slate .65, floor .75, metal 1), a random
// number per piece. UV: the place on the piece in metres; UV2: its size.
// INSTANCE_CUSTOM: like crag.gdshader (moss, tone, lake level, ground level).

uniform bool textured = false;
uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_ah : source_color, filter_linear_mipmap, repeat_enable;
uniform bool mossy = false;
uniform vec3 base_color : source_color = vec3(0.45);
uniform float uv_m = 1.9;
uniform float wetness = 0.0;
// for a single model, which has no INSTANCE_CUSTOM
instance uniform float moss : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_pos;
varying vec3 v_normal;
varying flat vec4 v_own;
varying flat vec2 v_kind;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
	v_own = INSTANCE_CUSTOM;
	v_own.x = max(v_own.x, moss);
	v_own.zw += MODEL_MATRIX[3].y;
	v_kind = COLOR.rg;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5);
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

void fragment() {
	vec3 n = normalize(v_normal);
	float shade = v_kind.y;
	float up = v_pos.y - v_own.w;
	vec2 at = UV + vec2(shade * 37.0, shade * 91.0);
	vec4 a = textured ? texture(albedo_height, at / uv_m) : vec4(base_color, 0.5);
	vec4 d = textured ? texture(normal_rough_ao, at / uv_m) : vec4(0.5, 0.5, 0.9, 1.0);
	// metres to the nearest edge of the piece; the line of it wanders
	vec2 rim = min(UV, UV2 - UV);
	float near = min(rim.x, rim.y) + (a.a - 0.5) * 0.035;
	vec3 color = a.rgb;
	float rough = d.b;
	float ao = d.a;
	vec3 bent = n;
	float soak = 1.0;
	if (v_kind.x < 0.12) { // stones: each its own colour, mortar washed out of the joints
		vec3 tint = mix(vec3(0.84, 0.86, 0.9), vec3(1.22, 1.1, 0.92), fract(shade * 7.13));
		color = a.rgb * tint * mix(0.72, 1.18, shade);
		// farther away a joint is thinner than a pixel: wider, but fainter
		float pixel = max(length(dFdx(UV)), length(dFdy(UV)));
		float joint = (1.0 - smoothstep(0.004, 0.026 + pixel, near)) * 0.03 / (0.03 + pixel);
		color = mix(color, vec3(0.055, 0.05, 0.042), joint * 0.85);
		ao *= 1.0 - 0.6 * joint;
		// the edge of a stone is worn round
		vec2 side = step(rim, vec2(0.05)) * sign(UV - UV2 * 0.5) * (1.0 - rim / 0.05);
		vec3 t = normalize(dFdx(v_pos) * dFdy(UV.y) - dFdy(v_pos) * dFdx(UV.y));
		vec3 b = normalize(cross(n, t));
		t *= sign(dot(t, dFdx(v_pos)) * dFdx(UV.x) + dot(t, dFdy(v_pos)) * dFdy(UV.x) + 1e-9);
		b *= sign(dot(b, dFdx(v_pos)) * dFdx(UV.y) + dot(b, dFdy(v_pos)) * dFdy(UV.y) + 1e-9);
		bent = normalize(n + t * (side.x * 0.45 + d.r - 0.5) + b * (side.y * 0.45 + 0.5 - d.g));
	} else if (v_kind.x < 0.37) { // old wood: silver grey, darker in the grain and where it is damp
		float grain = noise(vec2(at.x * 1.7, at.y * 95.0)) * 0.6 + noise(vec2(at.x * 6.0, at.y * 240.0)) * 0.4;
		vec3 wood = mix(vec3(0.115, 0.085, 0.06), vec3(0.34, 0.31, 0.27), 0.25 + 0.6 * shade);
		color = wood * mix(0.5, 1.2, grain) * mix(0.75, 1.1, a.a);
		color *= mix(0.55, 1.0, smoothstep(0.0, 0.012, min(rim.x, rim.y)));
		rough = 0.88;
		ao = 1.0;
	} else if (v_kind.x < 0.62) { // clay tiles, bleached and blackened
		color = mix(vec3(0.2, 0.075, 0.045), vec3(0.42, 0.19, 0.11), shade) * mix(0.55, 1.25, a.a);
		color = mix(color, vec3(0.12, 0.11, 0.1), 0.6 * step(0.8, fract(shade * 5.7)));
		color *= mix(0.45, 1.0, smoothstep(0.0, 0.015, rim.x));
		rough = 0.8;
	} else if (v_kind.x < 0.7) { // slates: blue grey, some of them light with lichen
		color = mix(vec3(0.05, 0.058, 0.07), vec3(0.135, 0.145, 0.16), shade) * mix(0.6, 1.2, a.a);
		color = mix(color, vec3(0.2, 0.2, 0.15), 0.5 * step(0.86, fract(shade * 9.3)));
		color *= mix(0.45, 1.0, smoothstep(0.0, 0.03, rim.x));
		rough = 0.62;
	} else { // slabs on the ground: earth between them, dust and leaves on them
		color = mix(a.rgb * mix(0.6, 0.95, shade), vec3(0.1, 0.08, 0.055), smoothstep(0.4, 0.75, noise(v_pos.xz * 1.3)));
		color = mix(vec3(0.06, 0.05, 0.035), color, smoothstep(0.0, 0.04, near));
	}
	float green = 0.0;
	if (mossy) {
		float patches = noise(v_pos.xz * 1.1 + v_pos.y * 1.3) * 0.65 + a.a * 0.35;
		float flat_on_top = smoothstep(0.35, 0.8, n.y);
		float seat = max(flat_on_top, 0.85 * (1.0 - smoothstep(0.1, 1.3, up)));
		green = smoothstep(0.0, 0.2, seat * v_own.x * 1.5 - patches);
		vec3 grown = texture(moss_ah, (n.y > 0.5 ? v_pos.xz : vec2(v_pos.x + v_pos.z, v_pos.y)) / 1.6).rgb;
		color = mix(color, grown * 0.85, green * 0.9);
		bent = normalize(mix(bent, n, green * 0.5));
		rough = mix(rough, 0.95, green);
	}
	// rain runs down in streaks, earth splashes up at the foot
	float streak = smoothstep(0.55, 0.85, noise(vec2((v_pos.x + v_pos.z) * 2.6, v_pos.y * 0.22)));
	color *= 1.0 - 0.32 * streak * (1.0 - abs(n.y));
	color *= mix(0.55, 1.0, smoothstep(-0.05, 0.55, up + (a.a - 0.5) * 0.4));
	soak = wetness * clamp(0.45 + n.y, 0.0, 1.0);
	ALBEDO = color * mix(1.0, 0.5, soak);
	ROUGHNESS = mix(rough, 0.3, soak * (1.0 - 0.5 * green));
	AO = ao;
	NORMAL = normalize((VIEW_MATRIX * vec4(FRONT_FACING ? bent : -bent, 0.0)).xyz);
}
