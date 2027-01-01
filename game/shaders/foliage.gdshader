shader_type spatial;
render_mode cull_disabled;
// Tree tiers T0-T2 (06 §A3, §A4): one surface per tier mesh holding bark and
// leaf cards (Q-110); a vertex is a card when its flutter weight (colour G)
// is above 0.25, bark when it is 0. Cards cut their alpha. Per instance
// (MultiMesh custom data): r wind phase, g tint (-1..1). Vertex colour as in
// tree_wind.gdshaderinc.

#include "res://shaders/common/tree_wind.gdshaderinc"
#include "res://shaders/common/tree_fade.gdshaderinc"
#include "res://shaders/common/plant_look.gdshaderinc"
#include "res://shaders/common/trunk_foot.gdshaderinc"
#include "res://shaders/common/crown_gaps.gdshaderinc"
#include "res://shaders/common/land_colour.gdshaderinc"
#include "res://shaders/common/area_look.gdshaderinc"

uniform int tier : hint_range(0, 2) = 0;
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_nra : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D leaf_nra : filter_linear_mipmap, repeat_enable;
uniform float height_m = 10.0;
uniform float flex = 0.0;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;
// Off for a single tree drawn outside the tiers (a falling tree): always shown.
uniform bool tier_fade = true;
// How far the leaves take the colour of the land (0..1, per species).
uniform float land_share : hint_range(0.0, 1.0) = 0.0;

// Share of the leaf cards that cast no shadow: a crown lies in its own shadow
// many times over, and each card costs in every cascade. Of trees between
// these heights (metres) up to SHADOW_THIN_TALL: their cards are as many but
// far larger, and one stands above the other over the whole shadow map.
const float SHADOW_THIN = 0.5;
const float SHADOW_THIN_TALL = 0.94;
const vec2 TALL_M = vec2(24.0, 50.0);
// A card turned further from the eye than x (cosine) is not drawn at all; up
// to y some of its leaves are missing. SPOTS: patches across the atlas.
const vec2 EDGE_ON = vec2(0.12, 0.42);
const float SPOTS = 30.0;

varying flat vec2 vis;
varying flat float tint;
// How far the bark of side branches takes the brown of young twigs (birch
// bark is white on the trunk only), soon after they leave the trunk.
uniform float twig_dark : hint_range(0.0, 1.0) = 0.0;
const vec3 TWIG = vec3(0.22, 0.15, 0.12);
varying float leaf;
varying float twig;
varying float shade;
varying vec3 foot_pos;
varying float foot_up;
varying vec2 across_light;
varying flat float tree_id;
varying flat vec4 land;
varying flat vec4 look;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 still = mat3(MODEL_MATRIX) * VERTEX;
	foot_up = still.y;
	foot_pos = still + origin;
	vec3 offset = tree_wind_offset(VERTEX, NORMAL, COLOR, INSTANCE_CUSTOM.r, origin, height_m, flex, wind_time);
	offset += tree_shake_offset(VERTEX.y, origin, height_m);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * offset;
	// in the shadow pass the view looks along the light
	across_light = (mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * VERTEX)).xy;
	tree_id = INSTANCE_CUSTOM.r;
	vis = tier_fade ? tree_tier_visibility(tier, origin) : vec2(1.0);
	tint = INSTANCE_CUSTOM.g;
	land = vec4(0.0);
	look = IN_SHADOW_PASS ? vec4(1.0) : area_look(origin.xz);
	if (!IN_SHADOW_PASS && land_share > 0.0) {
		land = land_colour(origin.xz, tree_id);
		land.a *= land_share;
	}
	leaf = COLOR.g > 0.25 ? 1.0 : 0.0;
	twig = COLOR.b;
	shade = crown_shade(COLOR.a);
	// the four corners of a card share their shade: it picks whole cards
	float thin = mix(SHADOW_THIN, SHADOW_THIN_TALL, smoothstep(TALL_M.x, TALL_M.y, height_m));
	if (IN_SHADOW_PASS && leaf > 0.5 && fract(COLOR.a * 91.7) < thin) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (!tree_dither_keep(vis, FRAGCOORD.xy, IN_SHADOW_PASS ? 0.0 : frame_beat)) {
		discard;
	}
	// Each pixel samples only the pair it shows: leaf cards overlap many
	// times, most of all in the shadow cascades. Explicit derivatives keep
	// the mips valid inside the branches.
	bool is_leaf = leaf > 0.5;
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec4 a = vec4(1.0);
	if (is_leaf) {
		a = textureGrad(leaf_albedo, UV, dx, dy);
		if (a.a < alpha_cut) {
			discard;
		}
		if (!IN_SHADOW_PASS) {
			// A card seen along its edge is a smear of squeezed leaves: as it
			// turns away it loses one leaf after the other.
			vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
			// crooked patches as large as leaves: a grid would show against the sky
			vec2 spot = floor(UV * SPOTS + 0.7 * sin(UV.yx * vec2(97.0, 83.0)));
			float turn = fract(sin(dot(spot, vec2(12.9898, 78.233))) * 43758.5453);
			if (abs(dot(face, VIEW)) < mix(EDGE_ON.x, EDGE_ON.y, turn)) {
				discard;
			}
		}
		if (IN_SHADOW_PASS && in_crown_gap(across_light, tree_id)) {
			discard;
		}
	}
	if (!IN_SHADOW_PASS) {
		vec4 n;
		if (is_leaf) {
			n = textureGrad(leaf_nra, UV, dx, dy);
		} else {
			a = textureGrad(bark_albedo, UV, dx, dy);
			n = textureGrad(bark_nra, UV, dx, dy);
			a.rgb *= mix(vec3(1.0), TWIG, twig_dark * smoothstep(0.0, 0.35, twig));
		}
		vec3 c = tree_tinted(is_leaf ? land_coloured(a.rgb, land) : a.rgb, tint);
		if (!is_leaf && tier_fade && foot_up < 3.0) {
			c = trunk_foot(c, foot_pos, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, foot_up, a.a);
		}
		ALBEDO = looked(is_leaf ? plant_colour(c) * shade : c * mix(1.0, 0.5, plant_night), look);
		BACKLIGHT = is_leaf ? leaf_through(ALBEDO, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz) : vec3(0.0);
		if (is_leaf) {
			EMISSION = leaf_glow(ALBEDO, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, COLOR.a, dot(NORMAL, VIEW));
		}
		SPECULAR = is_leaf ? plant_look.w : 0.3;
		vec2 d = n.rg * 2.0 - 1.0;
		NORMAL_MAP = vec3(n.rg, sqrt(max(1.0 - dot(d, d), 0.0)) * 0.5 + 0.5);
		ROUGHNESS = n.b;
		AO = n.a * COLOR.a;
		if (is_leaf && !FRONT_FACING) {
			NORMAL = -NORMAL;  // keep the soft crown normal on the card's back face
		}
	}
}
