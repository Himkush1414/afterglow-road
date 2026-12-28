// A bank of mist or a low cloud: a wide soft quad that turns to the camera
// about its upright axis and drifts with the wind. It fades in and out over
// one drift, so that its return to the start is never seen. Per instance
// (MultiMesh custom data): r phase, g strength 0..1. Define SOFT to fade it
// where it meets the scene (reads the depth texture).

#include "res://shaders/common/wind.gdshaderinc"

uniform vec3 colour : source_color = vec3(0.8, 0.85, 0.9);
// Added toward the sun, and the direction to it.
uniform vec3 sun_colour : source_color = vec3(0.0);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float density : hint_range(0.0, 1.0) = 0.5;
uniform float drift_m = 40.0;
uniform float period_s = 120.0;
uniform float near_m = 30.0;
// Light of a lightning strike inside the clouds: how much, where, how far.
uniform float flash = 0.0;
uniform vec3 flash_at = vec3(0.0);
uniform float flash_m = 1.0;
#ifdef SOFT
uniform float soft_m = 9.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
#endif

varying flat float v_phase;
varying flat float v_strength;
varying vec3 v_world;

void vertex() {
	float life = fract(wind_time / period_s + INSTANCE_CUSTOM.r);
	v_phase = INSTANCE_CUSTOM.r;
	v_strength = INSTANCE_CUSTOM.g * smoothstep(0.0, 0.3, life) * smoothstep(1.0, 0.7, life);
	vec3 centre = MODEL_MATRIX[3].xyz;
	centre.xz += wind_dir * (life - 0.5) * drift_m;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 toward = vec3(eye.x - centre.x, 0.0, eye.z - centre.z);
	float away = length(toward);
	vec3 side = away > 0.01 ? normalize(cross(vec3(0.0, 1.0, 0.0), toward)) : vec3(1.0, 0.0, 0.0);
	v_strength *= smoothstep(near_m * 0.3, near_m, away);
	v_world = centre + side * VERTEX.x * length(MODEL_MATRIX[0].xyz)
			+ vec3(0.0, VERTEX.y * length(MODEL_MATRIX[1].xyz), 0.0);
	// nothing to draw: no fragments
	POSITION = v_strength > 0.004 ? PROJECTION_MATRIX * VIEW_MATRIX * vec4(v_world, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	// Two layers of noise slide over each other: the bank never keeps its shape.
	vec2 at = vec2(UV.x * 0.55, UV.y * 0.16) + v_phase * vec2(3.7, 9.1);
	float n = texture(wind_noise, at + vec2(wind_time * 0.004, 0.0)).r * 0.6
			+ texture(wind_noise, at * 2.7 - vec2(wind_time * 0.006, 0.0)).r * 0.4;
	float body = 1.0 - smoothstep(0.15, 1.0, length(p * vec2(1.0, 0.9)) + (0.5 - n) * 0.9);
	float a = body * density * v_strength;
#ifdef SOFT
	vec4 q = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	float behind = -q.z / q.w + (VIEW_MATRIX * vec4(v_world, 1.0)).z;
	a *= smoothstep(0.0, soft_m, behind);
#endif
	vec3 look = normalize(v_world - CAMERA_POSITION_WORLD);
	ALBEDO = colour + sun_colour * pow(max(dot(look, sun_dir), 0.0), 6.0) * 0.6;
	vec3 from_flash = (v_world - flash_at) / flash_m;
	ALBEDO += vec3(0.62, 0.72, 1.0) * flash * exp(-dot(from_flash, from_flash) * 2.0);
	ALPHA = a;
}
