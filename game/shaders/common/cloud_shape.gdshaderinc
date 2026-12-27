// Where the cumulus noise (0..1) becomes cloud for a cover of 0..1, shared
// by the clouds in the sky and their shadow on the ground. The noise values
// crowd around 0.5, so a threshold of 1 - cover would leave almost nothing
// at a low cover; this one hides about `cover` of the sky.
float cloud_edge(float cover) {
	return 0.73 - 0.54 * cover + 0.3 * (1.0 - smoothstep(0.0, 0.12, cover))
			- 0.25 * smoothstep(0.85, 1.0, cover);
}

// The cumulus noise at `uv` (in repeats): single clouds gathered in banks
// with open sky between them, which also hides the repeat.
float cloud_noise(sampler2D tex, vec2 uv, float lod) {
	float bank = textureLod(tex, uv * 0.19 + 0.31, 1.0).r - 0.5;
	return textureLod(tex, uv, lod).r + bank * 0.55;
}

float cloud_amount(float n, float cover) {
	float edge = cloud_edge(cover);
	return smoothstep(edge - 0.08, edge + 0.12, n);
}
