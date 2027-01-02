shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
// Terrain patch (05 §5). Every instance has the identity transform; the patch
// is placed from INSTANCE_CUSTOM = (corner x, corner z, size, level + 0.5 when
// drawn as a quadrant). Positions are formed in whole-sample units, so
// vertices shared by two patches are bit-identical. The morph uses the eye
// and lift of the last selection (not the live camera), like the selection.
// Culling is off: at grazing angles vertex snapping can flip a sliver
// triangle's screen winding, and culling it left pinholes at crests.
// Lighting is the shared cloud_direct_light (cloud shadows dim the sun).

#include "res://shaders/common/cloud_shadow.gdshaderinc"
#include "res://shaders/common/land_colour.gdshaderinc"
#include "res://shaders/common/area_look.gdshaderinc"
#include "res://shaders/common/rain_roof.gdshaderinc"

uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform float sample_m = 2.0;
uniform float origin_offset = 0.0;
uniform float size_m = 1.0;
uniform float height_scale = 0.02;
uniform float height_offset = 0.0;
uniform float r0 = 160.0;
uniform float morph_start = 0.8;
uniform float base_quads = 32.0;
uniform vec3 eye = vec3(0.0);
uniform float lift = 0.0;

// Ground surface (fragment). Layer weights: biome (bilinear over the four
// nearest cells) -> slope layers -> mask R (way) and G (wet) -> height blend
// with each layer's height (albedo alpha); beyond macro_near_m the far colour
// takes over (fully at macro_far_m); weather wetness darkens and smooths, as does the wet
// ground at a shore, and fills hollows on flat ground with puddles.
const int MAX_LAYERS = 12;
uniform sampler2D biome_tex : filter_nearest, repeat_disable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform sampler2D macro_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray layer_ah : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layer_nra : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_mask = false;
uniform bool use_macro = false;
uniform int layer_count = 0;
uniform float biome_cell_m = 16.0;
uniform int biome_layer[32];
uniform int slope_layer[2];
uniform float slope_deg[2];
uniform float slope_blend_deg = 0.0;
uniform int dirt_layer = -1;
uniform int mud_layer = -1;
uniform int triplanar_layer = -1;
// Colour of each layer times this; 1 = as painted.
uniform vec3 layer_tint[12];
// How far a layer takes the leaf colour of the land: the leaves lying there.
uniform float layer_land[12];
// Metres one repeat of each layer's texture covers.
uniform float layer_tile[12];
// Layers that lie in patches inside another one (litter and moss in the
// forest, pebbles on the bank): patch_in, patch_layer; patch_shape = (size of
// a patch in metres, share of the ground covered, width of the edge 0..1).
const int MAX_PATCHES = 10;
uniform int patch_count = 0;
uniform int patch_in[8];
uniform int patch_layer[8];
uniform vec3 patch_shape[8];
// Tiling noise (r, g: two fields, both spread evenly over 0..1).
// Borders between biome cells wander by this many metres.
uniform float border_wander_m = 0.0;
// Broad lighter and darker areas: strength 0..1.
uniform float broad_variation = 0.0;
// Two shifted samples per layer hide the repeat of its texture (desktop).
uniform bool break_tiling = false;
uniform float height_blend = 0.0;
uniform float macro_near_m = 0.0;
uniform float macro_far_m = 0.0;
uniform float wetness = 0.0;
uniform float wet_albedo = 1.0;
uniform float wet_roughness = 1.0;
// The plants of each layer where they are too far to be drawn: their colour
// and the share of the ground they hide (rgb, a), from cover_from_m on and
// fully at cover_to_m.
uniform vec4 layer_cover[12];
uniform float cover_from_m = 0.0;
uniform float cover_to_m = 0.0;
// A field of flowers (FlowerDrifts): its biome (-1: none), per kind its
// colour and the upper end of its share, and how much of the ground they hide.
#include "res://shaders/common/flower_drifts.gdshaderinc"
// How large its single spots look (pixels), and how clearly they stand apart.
uniform float speck_px = 3.2;
uniform float speck_contrast : hint_range(0.0, 1.0) = 0.8;
// How wet the ground is where the mask marks a shore, in any weather.
uniform float shore_wet : hint_range(0.0, 1.0) = 0.0;
// Share of flat ground under puddles when it is fully wet.
uniform float puddle_cover : hint_range(0.0, 1.0) = 0.0;

// Water level beside lakes and rivers (RG8 height codes, 0 = none near) and of
// the sea. The ground is wet by its height above that: a film of water up to
// x metres, dark and soaked up to y, dry from z on; w how far the noise moves
// the line up and down. z = 0: off.
uniform sampler2D water_levels : filter_nearest, repeat_disable;
uniform float sea_level = 0.0;
uniform vec4 wet_band = vec4(0.0);
uniform float wet_band_albedo : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_pos;

// Quads along one side of the mesh that is drawn; base_quads or more.
uniform float mesh_quads = 32.0;

float h_at(ivec2 t) {
	ivec2 last = textureSize(height_tex, 0) - ivec2(1);
	vec2 rg = texelFetch(height_tex, clamp(t, ivec2(0), last), 0).rg;
	return (rg.r * 255.0 + rg.g * 255.0 * 256.0) * height_scale - height_offset;
}

// Bilinear height at a position in sample units.
float height_at_idx(vec2 idx) {
	ivec2 i = ivec2(floor(idx));
	vec2 f = idx - vec2(i);
	float a = mix(h_at(i), h_at(i + ivec2(1, 0)), f.x);
	float b = mix(h_at(i + ivec2(0, 1)), h_at(i + ivec2(1, 1)), f.x);
	return mix(a, b, f.y);
}

// The biome with snow on everything that is not too steep (-1: none).
uniform int snow_biome = -1;

// Openings in the ground, as rectangles on the map (Caves); near the eye only,
// farther away the ground is too coarse to cut them out.
const int MAX_HOLES = 4;
uniform vec4 holes[MAX_HOLES];
uniform int hole_count = 0;

bool is_open(vec2 map) {
	for (int i = 0; i < hole_count; i++) {
		if (all(greaterThanEqual(map, holes[i].xy)) && all(lessThanEqual(map, holes[i].zw))) {
			return true;
		}
	}
	return false;
}

void vertex() {
	vec2 origin_idx = round((INSTANCE_CUSTOM.xy + origin_offset) / sample_m);
	float level = floor(INSTANCE_CUSTOM.w);
	float quads = fract(INSTANCE_CUSTOM.w) > 0.25 ? base_quads * 0.5 : base_quads;
	float range = r0 * exp2(level);
	float step_idx = INSTANCE_CUSTOM.z / (quads * sample_m);
	vec2 g = floor(round(VERTEX.xz * mesh_quads) * (quads / mesh_quads));
	// Morph in the global grid: G = origin / step + g is an exact integer and
	// step a power of two, so two patches with different origins that share a
	// vertex compute it bit-identically (a local g would round differently).
	vec2 grid = origin_idx / step_idx + g;
	vec2 idx = grid * step_idx;
	vec2 dxz = idx * sample_m - origin_offset - eye.xz;
	float d = sqrt(dot(dxz, dxz) + lift * lift);
	float k = clamp((d - morph_start * range) / ((1.0 - morph_start) * range), 0.0, 1.0);
	grid -= fract(grid * 0.5) * 2.0 * k;
	idx = grid * step_idx;
	vec2 wxz = idx * sample_m - origin_offset;
	VERTEX = vec3(wxz.x, height_at_idx(idx), wxz.y);
	v_pos = VERTEX;
	vec2 n = textureLod(normal_tex, idx * sample_m / size_m, 0.0).rg * 2.0 - 1.0;
	NORMAL = normalize(vec3(n.x, sqrt(max(1.0 - dot(n, n), 0.0)), n.y));
	if (hole_count > 0 && level < 1.0 && is_open(idx * sample_m)) {
		// No number at all: every triangle with this corner is left out.
		VERTEX = vec3(sqrt(-1.0 - d * d));
	}
}

// Height of the ground at v_pos above the water beside it; 1000 when there is
// none near.
float above_water(vec2 map) {
	vec2 idx = map / size_m * vec2(textureSize(water_levels, 0)) - 0.5;
	ivec2 i = ivec2(floor(idx));
	vec2 f = idx - vec2(i);
	float sum = 0.0;
	float share = 0.0;
	for (int k = 0; k < 4; k++) {
		ivec2 o = ivec2(k & 1, k >> 1);
		vec2 rg = texelFetch(water_levels, max(i + o, ivec2(0)), 0).rg;
		float code = rg.r * 255.0 + rg.g * 255.0 * 256.0;
		if (code < 0.5) {
			continue;
		}
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y) + 1e-5;
		sum += code * w;
		share += w;
	}
	if (share <= 0.0) {
		return v_pos.y < sea_level + 3.0 ? v_pos.y - sea_level : 1000.0;
	}
	return v_pos.y - (sum / share * height_scale - height_offset);
}

// Moves `amount` of every weight onto `layer`.
void pull(inout float w[MAX_LAYERS], int layer, float amount) {
	if (layer < 0 || amount <= 0.0) {
		return;
	}
	for (int i = 0; i < MAX_LAYERS; i++) {
		w[i] *= 1.0 - amount;
	}
	w[layer] += amount;
}

vec4 fetch_layer(sampler2DArray tex, int layer, vec2 uv, vec2 dx, vec2 dy) {
	return textureGrad(tex, vec3(uv, float(layer)), dx, dy);
}

// The triplanar layer at `pos`: from the sides the ground faces, shifted like
// the others, and farther away more and more from the same texture read much
// larger, or its repeats show on a whole mountain side.
vec4 sample_sides(sampler2DArray tex, int layer, vec3 pos, vec3 n, vec2 hide, vec3 dx, vec3 dy) {
	float size = max(layer_tile[layer], 0.01);
	vec3 b = pow(abs(n), vec3(4.0));
	b = max(b / (b.x + b.y + b.z) - 0.05, vec3(0.0));
	b /= b.x + b.y + b.z;
	float large = break_tiling ? 0.75 * smoothstep(15.0, 90.0, distance(pos, eye)) : 0.0;
	vec4 sum = vec4(0.0);
	for (int k = 0; k < 2; k++) {
		float part = k == 0 ? 1.0 - hide.y : hide.y;
		if (!break_tiling) {
			part = float(1 - k);
		}
		if (part <= 0.0) {
			continue;
		}
		vec2 shift = break_tiling ? sin(vec2(3.0, 7.0) * (hide.x + float(k))) : vec2(0.0);
		for (int s = 0; s < 2; s++) {
			float share = part * (s == 0 ? 1.0 - large : large);
			if (share <= 0.0) {
				continue;
			}
			float m = s == 0 ? size : size * 5.7;
			vec3 p = pos / m;
			vec3 px = dx / m;
			vec3 py = dy / m;
			if (b.x > 0.0) {
				sum += textureGrad(tex, vec3(p.zy + shift, float(layer)), px.zy, py.zy) * b.x * share;
			}
			if (b.y > 0.0) {
				sum += textureGrad(tex, vec3(p.xz + shift, float(layer)), px.xz, py.xz) * b.y * share;
			}
			if (b.z > 0.0) {
				sum += textureGrad(tex, vec3(p.xy + shift, float(layer)), px.xy, py.xy) * b.z * share;
			}
		}
	}
	return sum;
}

// The layer at `pos`: seen from above, or from three sides (tri). `hide` =
// (which pair of shifts, how far from the first to the second): the texture
// is read at one of eight shifts, crossfading where the shift changes.
vec4 sample_layer(sampler2DArray tex, int layer, vec3 pos, vec3 n, bool tri, vec2 hide, vec3 dpx, vec3 dpy) {
	float size = max(layer_tile[layer], 0.01);
	if (tri) {
		return sample_sides(tex, layer, pos, n, hide, dpx, dpy);
	}
	vec2 uv = pos.xz / size;
	vec2 dx = dpx.xz / size;
	vec2 dy = dpy.xz / size;
	if (!break_tiling) {
		return fetch_layer(tex, layer, uv, dx, dy);
	}
	vec2 a = sin(vec2(3.0, 7.0) * hide.x);
	vec2 b = sin(vec2(3.0, 7.0) * (hide.x + 1.0));
	if (hide.y <= 0.0) {
		return fetch_layer(tex, layer, uv + a, dx, dy);
	}
	if (hide.y >= 1.0) {
		return fetch_layer(tex, layer, uv + b, dx, dy);
	}
	return mix(fetch_layer(tex, layer, uv + a, dx, dy), fetch_layer(tex, layer, uv + b, dx, dy), hide.y);
}

// Lighter and darker beds of rock, one above the other and slightly tilted,
// and dark streaks where water runs down.
vec3 beds(vec2 map, float y) {
	float lie = y + dot(map, vec2(0.05, -0.035)) + (texture(ground_noise, map / 83.0).r - 0.5) * 7.0;
	float bed = texture(ground_noise, vec2(lie / 61.0, 0.31)).r * 0.6 + texture(ground_noise, vec2(lie / 17.0, 0.77)).g * 0.4;
	float streak = texture(ground_noise, vec2(dot(map, vec2(0.8, 0.6)) / 19.0, y / 160.0)).g;
	return mix(vec3(0.72, 0.73, 0.76), vec3(1.14, 1.1, 1.03), smoothstep(0.25, 0.75, bed))
		* (1.0 - 0.3 * smoothstep(0.6, 0.9, streak));
}

float dot_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// One flower head or tuft in each cell of `size` metres: x how much of it lies
// at `map` (0..1), y a random number of its own. A share `full` of the cells
// has one. `soft`: how wide its edge is, in cells.
vec2 one_dot(vec2 map, float size, float full, float soft) {
	vec2 at = map / size;
	vec2 cell = floor(at);
	float own = dot_hash(cell);
	float wide = mix(0.20, 0.44, dot_hash(cell + 71.7));
	vec2 lie = vec2(dot_hash(cell + 13.1), dot_hash(cell + 37.9));
	vec2 off = at - cell - mix(vec2(wide), vec2(1.0 - wide), lie);
	off.x += off.y * (own - 0.5) * 0.9;
	return vec2((1.0 - smoothstep(wide - soft, wide + soft, length(off))) * step(own, full), fract(own * 7.31));
}

// Single flowers far away: dots that stay a few pixels large at any distance.
// Two sizes, one twice the other, blend, so nothing jumps while one walks; both
// lie askew to the map and to each other, so no rows are seen. x: how much of a
// flower, y: its random number, z: how clearly single ones can be told apart.
vec3 specks(vec2 map, float full) {
	float a = length(dFdx(map));
	float b = length(dFdy(map));
	// from the side a pixel covers a long strip of the ground: finer than that
	// strip, else only bands are left, but not as fine as it is narrow
	float pixel = pow(max(a, b), 0.6) * pow(max(min(a, b), 0.0001), 0.4);
	float level = max(log2(pixel * speck_px), -2.5);
	float size = exp2(floor(level));
	float soft = clamp(0.35 * pixel / size, 0.04, 0.3);
	// the cells are bent by noise a few cells wide: no straight rows
	vec2 bent = (texture(ground_noise, map / (size * 23.0)).rg - 0.5) * 5.0
		+ (texture(ground_noise, map / (size * 61.0) + 0.37).gr - 0.5) * 9.0;
	vec2 fine = one_dot(mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * map + bent * size, size, full, soft);
	bent = (texture(ground_noise, map / (size * 46.0)).rg - 0.5) * 5.0
		+ (texture(ground_noise, map / (size * 122.0) + 0.37).gr - 0.5) * 9.0;
	vec2 wide = one_dot(mat2(vec2(0.946, -0.326), vec2(0.326, 0.946)) * map + bent * size * 2.0, size * 2.0, full, soft * 0.5);
	float part = fract(level);
	vec2 seen = vec2(fine.x * (1.0 - part), wide.x * part);
	return vec3(seen.x + seen.y, seen.x > seen.y ? fine.y : wide.y, smoothstep(0.4, 1.6, size * (1.0 + part) / max(a, b)));
}

void fragment() {
	vec2 map = v_pos.xz + origin_offset;
	vec2 nn = texture(normal_tex, map / size_m).rg * 2.0 - 1.0;
	vec3 n = normalize(vec3(nn.x, sqrt(max(1.0 - dot(nn, nn), 0.0)), nn.y));
	vec3 albedo = vec3(0.45);
	vec3 tint = vec3(1.0);
	float rough = 0.95;
	float ao = 1.0;
	vec3 nw = n;
	float rain_wet = wetness > 0.0 ? wetness * rained_on(v_pos) : 0.0;
	float soaked = rain_wet;
	float puddle = 0.0;
	vec4 cover = vec4(0.0);
	vec2 blooms = vec2(0.0);
	float snow = 0.0;
	if (layer_count > 0) {
		float w[MAX_LAYERS];
		for (int i = 0; i < MAX_LAYERS; i++) {
			w[i] = 0.0;
		}
		vec3 dpx = dFdx(v_pos);
		vec3 dpy = dFdy(v_pos);
		vec2 wander = texture(ground_noise, map / 47.0).rg - 0.5;
		wander += (texture(ground_noise, map / 11.0).gr - 0.5) * 0.35;
		vec2 c = (map + wander * 2.0 * border_wander_m) / biome_cell_m - 0.5;
		ivec2 c0 = ivec2(floor(c));
		vec2 f = c - vec2(c0);
		ivec2 last = textureSize(biome_tex, 0) - ivec2(1);
		for (int k = 0; k < 4; k++) {
			ivec2 o = ivec2(k & 1, k >> 1);
			int id = int(texelFetch(biome_tex, clamp(c0 + o, ivec2(0), last), 0).r * 255.0 + 0.5);
			int layer = biome_layer[min(id, 31)];
			float bw = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
			if (layer >= 0) {
				w[layer] += bw;
			}
			blooms += vec2(equal(ivec2(id), drift_biome)) * bw;
			snow += id == snow_biome ? bw : 0.0;
		}
		// uneven, because the normals have cells wider than a bank
		float slope = degrees(acos(clamp(n.y, -1.0, 1.0))) + (wander.x + wander.y) * 9.0;
		vec4 m = use_mask ? texture(mask_tex, (map + wander * 1.6) / size_m) : vec4(0.0);
		for (int s = 0; s < 2; s++) {
			float half_band = max(slope_blend_deg * 0.5, 0.001);
			float steep = smoothstep(slope_deg[s] - half_band, slope_deg[s] + half_band, slope);
			pull(w, slope_layer[s], steep * (1.0 - m.b));
			// a bank of earth: bare soil between the grass
			if (s == 0) {
				pull(w, dirt_layer, steep * m.b * smoothstep(-0.05, 0.25, wander.y));
			}
		}
		if (use_mask) {
			pull(w, dirt_layer, m.r);
			pull(w, mud_layer, m.g);
			blooms *= (1.0 - m.r) * (1.0 - m.g);
			soaked = max(soaked, shore_wet * smoothstep(0.1, 0.7, m.g));
		}
		for (int p = 0; p < min(patch_count, MAX_PATCHES); p++) {
			int from = patch_in[p];
			int to = patch_layer[p];
			if (from < 0 || to < 0 || w[from] <= 0.001) {
				continue;
			}
			vec2 at = map / patch_shape[p].x + vec2(0.37, 0.71) * float(p);
			float f = texture(ground_noise, at * 0.25).r * 0.7 + texture(ground_noise, at * 1.1).g * 0.3;
			float edge = max(patch_shape[p].z, 0.01);
			float amount = smoothstep(1.0 - patch_shape[p].y - edge, 1.0 - patch_shape[p].y + edge, f) * w[from];
			w[from] -= amount;
			w[to] += amount;
		}
		// on a wall the place along the ground alone would shift whole columns alike
		float turn = texture(ground_noise, (map + v_pos.y * vec2(0.71, 0.53)) / 23.0).g * 8.0;
		vec2 hide = vec2(floor(turn), smoothstep(0.35, 0.65, fract(turn)));
		// height blend: layers whose height stands out win at the borders
		vec4 ah[MAX_LAYERS];
		float top = -1.0;
		for (int i = 0; i < MAX_LAYERS; i++) {
			if (i < layer_count && w[i] > 0.001) {
				ah[i] = sample_layer(layer_ah, i, v_pos, n, i == triplanar_layer, hide, dpx, dpy);
				if (i == triplanar_layer) {
					ah[i].rgb *= beds(map, v_pos.y);
				}
				top = max(top, ah[i].a + w[i]);
			}
		}
		float total = 0.0;
		// single leaves come from trees a few metres apart, so the colours mix
		vec2 blown = vec2(texture(ground_noise, map / 2.9).g, texture(ground_noise, map / 3.7 + 0.4).g) - 0.5;
		vec4 fallen = land_colour(v_pos.xz + blown * 26.0, 0.5);
		vec4 a = vec4(0.0);
		vec3 t_sum = vec3(0.0);
		vec4 nra = vec4(0.0);
		for (int i = 0; i < MAX_LAYERS; i++) {
			if (i < layer_count && w[i] > 0.001) {
				float bw = max(ah[i].a + w[i] - top + height_blend, 0.0) + 1e-4 * w[i];
				vec3 ground = land_coloured(ah[i].rgb, vec4(fallen.rgb, fallen.a * layer_land[i]));
				a += vec4(ground * layer_tint[i], ah[i].a) * bw;
				t_sum += layer_tint[i] * bw;
				cover += vec4(layer_cover[i].rgb * layer_cover[i].a, layer_cover[i].a) * bw;
				nra += sample_layer(layer_nra, i, v_pos, n, i == triplanar_layer, hide, dpx, dpy) * bw;
				total += bw;
			}
		}
		if (total > 0.0) {
			albedo = a.rgb / total;
			cover /= total;
			// lighter and darker, drier and greener areas a few steps to a field wide
			float broad = texture(ground_noise, map / 130.0).r + texture(ground_noise, map / 31.0).g - 1.0;
			albedo *= 1.0 + broad_variation * broad * vec3(1.0, 0.92, 0.8);
			tint = t_sum / total;
			nra /= total;
			rough = nra.b;
			ao = nra.a;
			// detail normal: texture x along world +x, texture up along world -z
			vec2 d = nra.rg * 2.0 - 1.0;
			vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
			vec3 bt = cross(n, t);
			// puddles stand in the hollows of the ground and of its texture
			if (puddle_cover * rain_wet > 0.0) {
				float low = texture(ground_noise, map / 19.0).r * 0.75 + texture(ground_noise, map / 5.3).g * 0.25;
				float cover = puddle_cover * rain_wet;
				float hollow = low + (a.a / total - 0.5) * 0.12;
				puddle = (1.0 - smoothstep(cover - 0.09, cover + 0.02, hollow)) * (1.0 - smoothstep(4.0, 9.0, slope));
				d *= 1.0 - puddle;
			}
			nw = normalize(n * sqrt(max(1.0 - dot(d, d), 0.0)) + t * d.x + bt * d.y);
		}
	}
	float far = clamp(
		(distance(v_pos, CAMERA_POSITION_WORLD) - macro_near_m) / max(macro_far_m - macro_near_m, 0.001),
		0.0,
		1.0
	);
	if (use_macro) {
		albedo = mix(albedo, texture(macro_tex, map / size_m).rgb * tint, far);
	}
	if (cover.a > 0.0 && cover_to_m > 0.0) {
		// tufts and gaps, coarser than a pixel for as long as possible
		float tufts = texture(ground_noise, map / 3.1).r * 0.6 + texture(ground_noise, map / 17.0).g * 0.4;
		float plants = smoothstep(cover_from_m, cover_to_m, distance(v_pos, CAMERA_POSITION_WORLD));
		plants *= clamp(cover.a + (tufts - 0.5) * 0.7, 0.0, 1.0);
		albedo = mix(albedo, cover.rgb / cover.a * (0.75 + 0.5 * tufts), plants);
		float bloom = max(blooms.x, blooms.y);
		if (bloom > 0.01) {
			// far away all colours together would look like bare soil: more and more green
			float off = distance(v_pos, CAMERA_POSITION_WORLD);
			int set = blooms.y > blooms.x ? 1 : 0;
			float share = drift_share[set] * mix(1.0, drift_far[set], smoothstep(60.0, 450.0, off));
			share *= 0.45 + 1.1 * tufts;  // in clumps, some thick and some thin
			// towards the edge of a patch fewer flowers, not paler ones
			float grown = drift_grown(set, map);
			vec3 spot = specks(map, clamp(share * 1.5, 0.0, 0.8) * grown * grown * bloom);
			float single = speck_contrast * spot.z;
			share = mix(share, spot.x * min(0.55 + share, 1.0), single);
			plants *= smoothstep(0.72, 0.9, n.y);  // none on steep banks
			albedo = mix(albedo, albedo * vec3(0.78, 1.0, 0.7), bloom * plants);
			vec3 petal = drift_colour(set, map, off, mix(0.5, spot.y, single));
			petal = max(mix(vec3(dot(petal, vec3(0.3, 0.6, 0.1))), petal, 1.0 + 0.45 * single), vec3(0.0));
			albedo = mix(albedo, petal, clamp(share, 0.0, 1.0) * plants * mix(bloom * grown, 1.0, single));
		}
	}
	nw = normalize(mix(nw, n, far));
	puddle *= 1.0 - far;
	float dark = mix(1.0, wet_albedo, soaked);
	float film = 0.0;
	if (wet_band.z > 0.0) {
		float up = above_water(map);
		if (up < wet_band.z + wet_band.w) {
			up += (texture(ground_noise, map / 2.7).r + texture(ground_noise, map / 0.9).g - 1.0) * wet_band.w;
			float band = 1.0 - smoothstep(wet_band.y, wet_band.z, up);
			film = 1.0 - smoothstep(wet_band.x * 0.5, wet_band.x, up);
			dark = min(dark, mix(1.0, wet_band_albedo, band));
			soaked = max(soaked, band);
		}
	}
	ALBEDO = looked(albedo, area_look(v_pos.xz)) * dark * (1.0 - 0.45 * puddle);
	ROUGHNESS = mix(mix(rough, wet_roughness, soaked), 0.08, puddle);
	ROUGHNESS = mix(ROUGHNESS, 0.52, film);  // smoother would glitter
	if (snow > 0.0) {
		// It lies on ledges, thins out on steep rock and is blown into long ripples.
		float worn = texture(ground_noise, map / 37.0).r + texture(ground_noise, map / 7.3).g * 0.5 - 0.75;
		float lies = smoothstep(0.66, 0.8, n.y + worn * 0.3) * smoothstep(0.25, 0.7, snow + worn * 0.4);
		vec2 wind = vec2(map.x * 0.8 + map.y * 0.6, (map.y * 0.8 - map.x * 0.6) * 0.22);
		vec2 drift = texture(ground_noise, wind / 9.0).rg + texture(ground_noise, wind / 2.3).gr * 0.35 - 0.67;
		float near = 1.0 - smoothstep(25.0, 90.0, distance(v_pos, CAMERA_POSITION_WORLD));
		// Grains close up, so that it is not one blur under the feet.
		float grain = texture(ground_noise, map / 0.37).r * 0.6 + texture(ground_noise, map / 0.11).g * 0.4 - 0.5;
		grain *= 1.0 - smoothstep(6.0, 30.0, distance(v_pos, CAMERA_POSITION_WORLD));
		vec3 white = mix(vec3(0.24, 0.31, 0.42), vec3(0.42, 0.46, 0.51), clamp(0.55 + drift.x * 1.4 + grain * 0.7, 0.0, 1.0));
		ALBEDO = mix(ALBEDO, white, lies);
		ROUGHNESS = mix(ROUGHNESS, 0.62, lies);
		ao = mix(ao, 1.0, lies);
		nw = normalize(mix(nw, n + vec3(drift.x + grain * 0.5, 0.0, drift.y - grain * 0.5) * 0.6 * near, lies));
	}
	// the sky map knows no trees: a puddle under them must not shine white
	// dry earth is rough inside its pores: next to no shine, even at a low angle
	SPECULAR = mix(mix(0.08, 0.2, soaked), 0.28, puddle);
	AO = ao;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}


void light() {
	cloud_direct_light(v_pos, NORMAL, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL,
			ROUGHNESS, METALLIC, DIFFUSE_LIGHT, SPECULAR_LIGHT);
}
