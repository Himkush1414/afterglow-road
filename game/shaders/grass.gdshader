shader_type spatial;
render_mode cull_disabled;
// Ground cover (06 §B4). Per instance (MultiMesh custom data): r fade key
// 0..1, g wind phase 0..1, ba the slope of the ground (rise per metre along x
// and z): the plant is sheared by it, so that every root stands on the
// ground and the blades still grow upright. Vertex colour R is the tip weight (0 at the root,
// 1 at the tip). The tip leans downwind by
//   tip × (lean_base + lean_per_ms × w) × blade height
// with w the gust field at the plant (wind.gdshaderinc, so gust fronts
// travel across the ground at the wind speed), plus a flutter of
// flutter_m at flutter_hz. Benders (xyz, radius; radius 0 = unused) push
// tips outward within their radius. A plant is drawn while its fade key is
// below the fade factor: 1 inside, falling linearly to 0 over the last
// fade_band of radius_m.

#include "res://shaders/common/wind.gdshaderinc"
#include "res://shaders/common/plant_look.gdshaderinc"
#include "res://shaders/common/area_look.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool use_texture = false;
// Colour of this plant type times this; 1 = as painted.
uniform vec3 tint = vec3(1.0);
uniform vec3 colour : source_color = vec3(0.32, 0.42, 0.16);
// Real blades: geometry in two colours, a mix per plant, lit like the ground.
uniform bool blades = false;
uniform vec3 colour_dry : source_color = vec3(0.5, 0.45, 0.25);
// Flowers and seed spikes on them (vertex colour G 1), a flower's centre (0.5).
uniform vec3 head_colour : source_color = vec3(0.6, 0.52, 0.35);
uniform vec3 centre_colour : source_color = vec3(0.75, 0.6, 0.15);
// Stones and twigs: no light shines through them.
uniform bool solid = false;
// 0 round, 1 broken: how far a stone's faces are flat.
uniform float facets : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;
// Mesh height at scale 1, in metres.
uniform float blade_height_m = 0.5;
// Lean, flutter and bender push: set from the "grass" tuning.
uniform float lean_base = 0.0;
uniform float lean_per_ms = 0.0;
uniform float flutter_m = 0.0;
uniform float flutter_hz = 1.0;
uniform float radius_m = 48.0;
uniform float fade_band = 0.3;
uniform vec4 benders[4];
uniform float bend_push = 0.0;
// Real blades get wider by this share per metre beyond WIDEN_FROM_M, at most
// WIDEN_MOST times: thinner than a pixel they flicker and vanish.
uniform float widen_per_m = 0.0;
const float WIDEN_FROM_M = 5.0;
const float WIDEN_MOST = 2.0;

// The colour of the ground seen from afar, the map offset and size in metres
// (size 0: unused), and its share at a plant's foot, at its tip and in all of
// it at the end of the radius: plants grow out of the ground, not on it.
uniform sampler2D ground_tex : source_color, filter_linear, repeat_disable;
uniform vec2 ground_map = vec2(0.0);
uniform vec3 ground_share = vec3(0.0);

varying flat float dry;
varying flat vec3 ground;
varying flat float away_share;
varying flat vec4 look;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	// Lush and dry stretches a few metres wide, and each plant its own way.
	float broad = textureLod(wind_noise, origin.xz / 41.0, 0.0).r * 0.7
			+ textureLod(wind_noise, origin.zx / 11.0, 0.0).r * 0.3;
	dry = smoothstep(0.45, 0.9, broad) * 0.6 + 0.35 * pow(fract(INSTANCE_CUSTOM.g * 7.31), 3.0);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float d = distance(origin.xz, eye.xz);
	look = area_look(origin.xz);
	ground = vec3(0.0);
	away_share = 0.0;
	if (ground_map.y > 0.0) {
		ground = textureLod(ground_tex, (origin.xz + ground_map.x) / ground_map.y, 0.0).rgb;
		away_share = smoothstep(0.3, 1.0, d / radius_m) * ground_share.z;
	}
	float keep = clamp((radius_m - d) / max(fade_band * radius_m, 0.001), 0.0, 1.0);
	if (INSTANCE_CUSTOM.r >= keep) {
		VERTEX = vec3(0.0);  // collapsed: no fragments
	} else {
		if (blades) {
			VERTEX.xz += UV * min(widen_per_m * max(d - WIDEN_FROM_M, 0.0), WIDEN_MOST);
		}
		mat3 m = mat3(MODEL_MATRIX);
		float scale = length(m[1]);
		float h = blade_height_m * scale;
		float tip = COLOR.r;
		vec2 dir = wind_dir;
		float w = wind_speed_at(origin);
		vec2 lean = dir * (lean_base + lean_per_ms * w) * h;
		lean += dir * flutter_m * sin(TAU * (flutter_hz * wind_time + INSTANCE_CUSTOM.g));
		for (int i = 0; i < 4; i++) {
			vec4 b = benders[i];
			vec2 away = origin.xz - b.xz;
			float r = length(away);
			if (b.w > 0.0 && r < b.w) {
				lean += (r > 0.001 ? away / r : dir) * (1.0 - r / b.w) * bend_push * h;
			}
		}
		// Keep the blade's length: the tip sinks as it leans.
		float l = min(length(lean), h * 0.95);
		vec2 shift = length(lean) > 0.0 ? normalize(lean) * l : vec2(0.0);
		float sink = h - sqrt(h * h - l * l);
		vec3 offset = vec3(shift.x, -sink, shift.y) * tip;
		offset.y += dot((m * VERTEX).xz, INSTANCE_CUSTOM.ba);
		VERTEX += inverse(m) * offset;
	}
}

void fragment() {
	vec3 c;
	float alpha = 1.0;
	if (blades) {
		// Each blade its own shade, its tip drier than its foot.
		c = mix(colour, colour_dry, clamp(dry + (COLOR.b - 0.5) * 0.5 + 0.25 * COLOR.r * COLOR.r, 0.0, 1.0));
		c *= 0.8 + 0.4 * COLOR.b;
		if (COLOR.g > 0.75) {
			// deep where petals join, lighter and a little paler at their rim
			c = head_colour * mix(vec3(0.42, 0.32, 0.38), vec3(1.12), smoothstep(0.0, 0.7, COLOR.b));
			c = mix(c, vec3(dot(c, vec3(0.33))) * 1.5, 0.16 * smoothstep(0.6, 1.0, COLOR.b));
		} else if (COLOR.g > 0.25) {
			c = centre_colour;
		}
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;  // both sides of a blade take the light of the ground
		}
	} else {
		vec4 a = use_texture ? texture(albedo_tex, UV) : vec4(colour, 1.0);
		c = a.rgb;
		alpha = a.a;
	}
	if (solid) {
		// weathered: lighter and darker spots a few centimetres wide
		vec3 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float spots = texture(wind_noise, at.xz * 0.9 + at.y * 0.7).r * 0.6;
		spots += texture(wind_noise, at.zx * 3.1 - at.y).r * 0.4;
		// each its own kind of stone: greyer and bluer, or warmer
		float kind = fract(COLOR.b * 7.7) - 0.5;
		c *= tint * (0.45 + 1.1 * spots) * (1.0 + kind * vec3(0.22, 0.04, -0.2));
		vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		NORMAL = normalize(mix(NORMAL, face * sign(dot(face, NORMAL)), facets));
	} else {
		c = plant_colour(c * tint);
	}
	if (ground_map.y > 0.0 && COLOR.g < 0.25) {
		float share = mix(ground_share.x, ground_share.y, smoothstep(0.0, 0.7, COLOR.r));
		c = mix(c, ground, max(share, away_share));
	}
	if (COLOR.g < 0.25 || solid) {
		c = looked(c, look);  // flowers stay as bright as they are
	}
	// Little light reaches the foot of a tuft.
	ALBEDO = c * (blades ? mix(0.35, 1.0, smoothstep(0.0, 0.6, COLOR.r)) : 0.6 + 0.4 * COLOR.r);
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.9;
	BACKLIGHT = solid ? vec3(0.0) : leaf_through(ALBEDO, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz) * (blades ? 0.5 : 1.0);
	SPECULAR = plant_look.w;
}
