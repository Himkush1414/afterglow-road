// Slow waves of still water near the camera, shared by the water surface and
// by what floats on it. Metres up, for the amplitude 1 m at the camera.

float still_wave(vec2 at, vec2 cam, float range_m, float time) {
	float fade = 1.0 - clamp(distance(at, cam) / max(range_m, 0.001), 0.0, 1.0);
	return fade * (sin(dot(at, vec2(0.11, 0.07)) + time * 1.1) * 0.6
		+ sin(dot(at, vec2(-0.05, 0.13)) + time * 0.8) * 0.4);
}
