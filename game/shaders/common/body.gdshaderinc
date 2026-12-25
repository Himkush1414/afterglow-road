// First-person body surface (10 §2 rule 5). Only the main camera lacks render
// layer 2; for it the vertex goes straight to view space
// through view_local, the mesh's transform relative to the camera built
// from local transforms under the player, so no world-sized number enters
// the maths. Mirrors (which have layer 2) and shadow passes use the normal
// model-view transform.

uniform mat4 view_local;
// The main camera leaves this surface out; mirrors and shadows keep it.
uniform bool hidden_first_person = false;
// How much of the left (x) and right (y) hand the main camera draws, 0..1:
// idle hands hang below the view, where their open sleeves would show.
uniform vec2 hands_shown = vec2(1.0);
varying float shown;
// Mirrors show this flat colour instead of the surface; alpha 0: the surface.
uniform vec4 mirror_colour : source_color = vec4(0.0);
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
// The main camera draws the body this much nearer in depth, so that a wall or
// a trunk close by does not cut the hands (ItemLook.VIEW_DEPTH).
uniform float view_depth : hint_range(0.01, 1.0) = 1.0;
// Body feedback (10 §2 rule 9): skin tinted towards flush_colour by flush.
uniform float flush : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flush_colour : source_color = vec3(1.0);
// Wet sheen: roughness moves towards wet_roughness by wet.
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float wet_roughness : hint_range(0.0, 1.0) = 1.0;
// Render checks: front faces glow green, back faces red, lighting-free.
uniform bool debug_faces = false;
// Double-sided surfaces show their back faces to mirrors only: the
// first-person camera would see a garment's inside through the hidden
// head's neck opening (T-10-8). Render checks switch this on as a control.
uniform bool back_faces_first_person = false;

// A shadow pass reports the main camera's layers but has the light's view.
bool is_main_camera(bool shadow_pass, uint visible_layers) {
	return !shadow_pass && (visible_layers & 2u) == 0u;
}

void vertex() {
	bool main_camera = is_main_camera(IN_SHADOW_PASS, CAMERA_VISIBLE_LAYERS);
	// The colour says which side of the body a vertex belongs to, so that a
	// hand may cross the middle. A mesh without colours (they read white) has
	// only its place: bodies face +Z, so their left is +X.
	bool left = COLOR.g > 0.5 ? VERTEX.x > 0.0 : COLOR.r > 0.5;
	shown = main_camera ? (left ? hands_shown.x : hands_shown.y) : 1.0;
	mat4 m = main_camera ? view_local : MODELVIEW_MATRIX;
	VERTEX = (m * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize((m * vec4(NORMAL, 0.0)).xyz);
	TANGENT = normalize((m * vec4(TANGENT, 0.0)).xyz);
	BINORMAL = normalize((m * vec4(BINORMAL, 0.0)).xyz);
	Z_CLIP_SCALE = main_camera ? view_depth : 1.0;
	if ((hidden_first_person && main_camera) || shown <= 0.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);  // one point behind the camera: nothing drawn
	}
}

void fragment() {
	if (!FRONT_FACING && !back_faces_first_person
			&& is_main_camera(IN_SHADOW_PASS, CAMERA_VISIBLE_LAYERS)) {
		discard;
	}
	if (shown < 1.0) {
		float grain = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (grain >= shown) {
			discard;
		}
	}
	vec4 c = albedo * texture(albedo_texture, UV);
	ALBEDO = c.rgb * mix(vec3(1.0), flush_colour, flush);
	if ((CAMERA_VISIBLE_LAYERS & 2u) != 0u) {
		ALBEDO = mix(ALBEDO, mirror_colour.rgb, mirror_colour.a);
	}
	ROUGHNESS = mix(roughness, wet_roughness, wet);
	if (debug_faces) {
		ALBEDO = vec3(0.0);
		EMISSION = FRONT_FACING ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	}
}
