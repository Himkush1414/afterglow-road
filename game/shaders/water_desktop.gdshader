shader_type spatial;
render_mode cull_disabled;
// Water, desktop path: the phone shading plus refraction of the scene behind
// the surface (screen texture, so the water is drawn after opaque objects),
// vertex waves on still water near the camera, and a mirror of what stands on
// the shores: a few steps along the mirrored ray through the depth texture.
#include "res://shaders/common/water.gdshaderinc"
#include "res://shaders/common/still_waves.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float wave_amplitude_m = 0.25;
uniform float wave_range_m = 200.0;
uniform float refraction_strength = 0.04;
// Steps of the mirrored ray (0: only the sky is mirrored); the first is this
// long, every next one MIRROR_GROWTH times the one before.
uniform int mirror_steps = 9;
const float MIRROR_FIRST_M = 1.5;
const float MIRROR_GROWTH = 1.8;
const int MIRROR_REFINE = 4;
// Ripples bend the mirrored ray by this share of their slope.
const float MIRROR_BEND = 0.5;
// A thing is met only where it stands at most this share of the last step
// before the ray: what is far nearer lies beside the ray, not in its way, and
// would hang into the water as a curtain of its lowest edge.
const float MIRROR_THICK = 1.5;
// Only what rises this far over the water is mirrored.
const float MIRROR_ABOVE_M = 0.03;

// Where in view space the thing drawn at `uv` is.
vec3 seen_at(vec2 uv, mat4 inv_projection) {
	vec4 p = inv_projection * vec4(uv * 2.0 - 1.0, textureLod(depth_tex, uv, 0.0).r, 1.0);
	return p.xyz / max(p.w, 1e-9);
}

// Whether what is drawn at `uv` stands before `p`, but by no more than `thick`
// metres, out of the water whose surface passes `from`. The bed seen through
// the water does not count.
bool stands_before(vec2 uv, vec3 p, vec3 from, vec3 up, mat4 inv_projection, float thick) {
	vec3 seen = seen_at(uv, inv_projection);
	return seen.z > p.z && seen.z < p.z + thick && dot(seen - from, up) > MIRROR_ABOVE_M;
}

// What the ray from `from` along `dir` meets on the screen (view space, `up`
// is up in the world): colour, and how sure that is.
vec4 mirrored(vec3 from, vec3 dir, vec3 up, mat4 projection, mat4 inv_projection) {
	float gone = 0.0;
	float last = 0.0;
	float next = MIRROR_FIRST_M;
	for (int i = 0; i < mirror_steps; i++) {
		last = gone;
		gone += next;
		next *= MIRROR_GROWTH;
		vec3 p = from + dir * gone;
		vec4 c = projection * vec4(p, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (c.w <= 0.0 || uv.y < 0.0 || uv.y > 1.0) {
			return vec4(0.0);
		}
		uv.x = clamp(uv.x, 0.001, 0.999);  // beside the picture: what is at its edge
		// Something in front of the water is not what the ray meets: it goes on
		// behind it, so that a reed does not cut a hole into the far shore.
		float thick = MIRROR_THICK * (gone - last);
		if (stands_before(uv, p, from, up, inv_projection, thick) && seen_at(uv, inv_projection).z <= from.z) {
			for (int k = 0; k < MIRROR_REFINE; k++) {
				float mid = 0.5 * (last + gone);
				vec3 q = from + dir * mid;
				vec4 cq = projection * vec4(q, 1.0);
				vec2 uq = cq.xy / cq.w * 0.5 + 0.5;
				uq.x = clamp(uq.x, 0.001, 0.999);
				if (stands_before(uq, q, from, up, inv_projection, thick) && seen_at(uq, inv_projection).z <= from.z) {
					gone = mid;
					uv = uq;
				} else {
					last = mid;
				}
			}
			return vec4(textureLod(screen_tex, uv, 1.0).rgb, smoothstep(0.0, 0.08, min(uv.y, 1.0 - uv.y)));
		}
	}
	return vec4(0.0);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_speed = UV2.x;
	v_half = UV2.y;
	if (!flowing) {
		vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float up = still_wave(v_world.xz, cam.xz, wave_range_m, TIME) * wave_amplitude_m
			* clamp(wind_speed, 0.0, 2.0) * 0.5;
		VERTEX.y += up;
		v_world.y += up;
	}
}

void fragment() {
	vec3 albedo;
	vec3 nm;
	float rough;
	float foam;
	float depth = max(v_world.y - ground_y(v_world.xz), 0.0);
	vec3 view = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	water_fragment(UV, TIME, depth, length(VERTEX), albedo, nm, rough, foam);
	vec2 bent = SCREEN_UV + (nm.xy * 2.0 - 1.0) * refraction_strength * clamp(depth, 0.0, 1.0);
	// What stands before the surface must not be smeared into the water.
	if (textureLod(depth_tex, bent, 0.0).r > FRAGCOORD.z) {
		bent = SCREEN_UV;
	}
	// The water dims what is seen by how deep that lies, not by the bed below
	// it: a fish or a stone near the surface stays bright over deep water.
	float seen_depth = clamp(dot(VERTEX - seen_at(bent, INV_PROJECTION_MATRIX), normalize(VIEW_MATRIX[1].xyz)), 0.0, depth);
	vec3 clear = water_clearness(seen_depth, view) * (1.0 - foam);
	float mirror = 0.02 + 0.98 * pow(1.0 - clamp(view.y, 0.0, 1.0), 5.0);
	ALBEDO = albedo * (vec3(1.0) - clear);
	vec2 lean = (nm.xy * 2.0 - 1.0) * MIRROR_BEND;
	vec3 up = normalize((VIEW_MATRIX * vec4(lean.x, 1.0, lean.y, 0.0)).xyz);
	vec4 shore = mirror_steps > 0 && FRONT_FACING
		? mirrored(VERTEX, reflect(normalize(VERTEX), up), normalize(VIEW_MATRIX[1].xyz), PROJECTION_MATRIX, INV_PROJECTION_MATRIX)
		: vec4(0.0);
	shore.a *= 1.0 - foam;
	EMISSION = textureLod(screen_tex, bent, 0.0).rgb * clear * (1.0 - mirror) + shore.rgb * shore.a * mirror;
	NORMAL_MAP = nm;
	ROUGHNESS = rough;
	SPECULAR = WATER_SPECULAR * sky_mirror * mix(0.35, 1.0, sky_share(view, vec3(0.0, 1.0, 0.0))) * (1.0 - shore.a);
	ALPHA = COLOR.a * water_presence(UV, depth);
	if (!FRONT_FACING) {
		ALPHA = 0.0;  // from below it is drawn by the view from under water
	}
}
