#include "res://shaders/common/cloud_shape.gdshaderinc"

uniform vec3 prev_zenith : source_color = vec3(0.0);
uniform vec3 next_zenith : source_color = vec3(0.0);
uniform vec3 prev_horizon : source_color = vec3(0.0);
uniform vec3 next_horizon : source_color = vec3(0.0);
uniform vec3 prev_horizon_sun : source_color = vec3(0.0);
uniform vec3 next_horizon_sun : source_color = vec3(0.0);
uniform vec3 prev_sun_colour : source_color = vec3(1.0);
uniform vec3 next_sun_colour : source_color = vec3(1.0);
uniform vec3 prev_sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 next_sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 prev_moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 next_moon_dir = vec3(0.0, -1.0, 0.0);
uniform float prev_stars = 0.0;
uniform float next_stars = 0.0;
// Star rotation about the pole, radians.
uniform float prev_star_angle = 0.0;
uniform float next_star_angle = 0.0;
uniform float prev_cloud_cover = 0.0;
uniform float next_cloud_cover = 0.0;
// What kind of clouds: how tall the heaps grow (x), how much thin ice cloud
// there is (y) and how many small cells high up (z), 0 .. 1 each; and how
// strong a rainbow (w).
uniform vec4 prev_cloud_kind = vec4(1.0, 0.5, 0.0, 0.0);
uniform vec4 next_cloud_kind = vec4(1.0, 0.5, 0.0, 0.0);
uniform float prev_cloud_darkness = 0.0;
uniform float next_cloud_darkness = 0.0;
// Glow band strength: sun and cloud fade times the story gain.
uniform float prev_glow = 0.0;
uniform float next_glow = 0.0;
uniform float blend_t0 = 0.0;
uniform float blend_s = 2.0;
uniform float time_rollover_s = 3600.0;
// Constant light added to the radiance map only (linear): ambient light
// never falls to black (08 §2.4).
uniform vec3 ambient_floor = vec3(0.0);
// Unit vector to the celestial pole.
uniform vec3 pole = vec3(0.0, 0.766, -0.643);

// How much darker the sun is at its edge, in red, green and blue.
const vec3 SUN_EDGE = vec3(0.50, 0.62, 0.74);
uniform float sun_radius_deg = 0.6;
uniform float sun_intensity = 40.0;
uniform float sun_halo_deg = 8.0;
uniform float moon_radius_deg = 1.0;
uniform vec3 moon_albedo : source_color = vec3(0.8, 0.8, 0.78);
uniform float moon_intensity = 2.0;
uniform float star_intensity = 3.0;
uniform float milky_intensity = 0.105;
// How fast the view turns, 0 (still) .. 1. Temporal smoothing takes most of
// the light of a point that moves over the picture; a still one keeps it all.
uniform float view_turn = 0.0;
// Share of a star's light that is shown while the view is still, so that it
// looks the same as in a turning one: bright stars, then ever fainter ones.
uniform vec4 star_still = vec4(0.5, 0.3, 0.2, 0.17);
// Light of the air itself, low over the horizon at night.
uniform vec3 air_glow : source_color = vec3(0.16, 0.34, 0.33);
uniform float air_glow_intensity = 0.05;
// Real seconds between two chances of a shooting star, and the chance.
uniform float meteor_every_s = 9.0;
uniform float meteor_chance = 0.55;
// The milky band: the great circle whose plane has this normal (in star space).
uniform vec3 milky_normal = vec3(0.35, 0.2, 0.915);
// Where along the band its bright heart lies, radians.
uniform float milky_heart = 1.2;
// A map of the far sky in star space instead of that band, and its light; the
// stars gather where it is bright. 0: no map.
uniform sampler2D deep_sky : source_color, filter_linear_mipmap, repeat_enable;
uniform float deep_sky_light = 0.0;

// Compass azimuth (radians) of the band's bright end.
uniform float glow_azimuth = 0.785;
uniform vec3 glow_centre : source_color = vec3(0.75, 0.91, 0.75);
uniform vec3 glow_edge : source_color = vec3(0.95, 0.85, 0.63);
// Gaussian sigma of the band across, radians.
uniform float glow_sigma = 0.1;
uniform vec2 glow_scroll = vec2(0.004, 0.007);
// How far the band wanders from its plane (sigmas), how much of it is threads
// (0..1), and the share of it that clouds in front take away.
uniform float glow_wander = 1.3;
uniform float glow_thread_share = 0.8;
uniform float glow_cloud_loss = 0.65;
uniform float glow_intensity = 0.1;
uniform float glow_end_gain = 2.5;
// Elevation (radians) below which the bright end is cut off: 0 draws the
// band down to the horizon; after the story's end it stops at the target.
uniform float glow_end_elev = 0.0;

uniform sampler2D cumulus_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cirrus_tex : filter_linear_mipmap, repeat_enable;
// Cloud drift in metres at blend_t0, and the wind (m/s) it continues with.
uniform vec2 cloud_offset = vec2(0.0);
uniform vec2 cloud_wind = vec2(0.0);
uniform float cumulus_height_m = 1500.0;
uniform float cumulus_tile_m = 2000.0;
uniform float cirrus_height_m = 8000.0;
uniform float cirrus_tile_m = 6000.0;
uniform float cirrus_drift = 0.3;
#ifdef DEEP_CLOUDS
// Billows that break the cumulus up: 1 in the middle of each, 0 between.
uniform sampler3D puff_tex : filter_linear, repeat_enable;
uniform float cumulus_thick_m = 900.0;
uniform float cells_height_m = 5200.0;
// A cube of cloud that repeats (red: big billows, green: small ones) instead
// of puff_tex, and metres per repeat. 0: none.
uniform sampler3D cloud_volume : filter_linear_mipmap, repeat_enable;
uniform float cloud_volume_m = 0.0;
// At night: where the brightest world stands, and its light on the clouds.
uniform vec3 night_lamp_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 night_lamp = vec3(0.0);
// Lightning inside the clouds: where it strikes, and how bright it is now.
uniform vec3 flash_dir = vec3(0.0, 1.0, 0.0);
uniform float flash = 0.0;
uniform vec3 flash_colour : source_color = vec3(0.72, 0.80, 1.0);
// How much of a cloud's middle the billows fill, the share of the small ones
// in its surface, and how firm it is.
uniform float cloud_fill = 0.71;
uniform float cloud_eat = 0.30;
uniform float cloud_firm = 9.0;
// Light of the sun and of the sky on them.
uniform float cloud_sun = 1.0;
uniform float cloud_sky = 1.0;
uniform float puff_tile_m = 1500.0;
// Share of the light lost per metre of the thickest cloud.
uniform float cloud_loss = 0.022;
uniform int cloud_steps = 40;
// 0..1, another value each frame while frames are blended (ShaderClock).
global uniform float frame_beat;
uniform float cloud_haze_m = 26000.0;
#endif

// Real seconds since blend_t0 on the wrapped TIME; a start slightly ahead of
// TIME counts as 0.
float since_t0() {
	float d = TIME - blend_t0;
	if (d < -0.5 * time_rollover_s) {
		d += time_rollover_s;
	} else if (d > 0.5 * time_rollover_s) {
		d -= time_rollover_s;
	}
	return max(d, 0.0);
}

float blend_w() {
	return clamp(since_t0() / max(blend_s, 1e-3), 0.0, 1.0);
}

#ifdef DEEP_CLOUDS
// How dense the cumulus is at world `xz` and height `h` (0 base .. 1 top):
// a flat base, steep sides and a round top, eaten into by billows, more so
// toward the top.
float cumulus_density(vec2 xz, float h, float edge, float lod) {
	// Billows push the outline about, or it would be as smooth as the noise.
	vec3 at = vec3(xz.x, h * cumulus_thick_m, xz.y) / puff_tile_m;
	float big = textureLod(puff_tex, at * 0.55 + 0.13, 0.0).r - 0.47;
	vec2 pushed = xz + vec2(big, -big) * 520.0;
	float n = cloud_noise(cumulus_tex, pushed / cumulus_tile_m, max(lod, 2.0));
	float column = clamp((n - edge + 0.05) / 0.17, 0.0, 1.0);
	if (column <= 0.0) {
		return 0.0;
	}
	// How high it towers: some stay low, some grow tall.
	float grown = textureLod(cumulus_tex, xz / (cumulus_tile_m * 0.61) + 0.43, 3.0).r;
	float top = pow(column * (2.0 - column), 0.4) * mix(0.42, 1.0, smoothstep(0.36, 0.64, grown));
	float shape = min(column * 4.0, 1.0) * smoothstep(0.0, 0.035, h)
			* clamp((top - h) / 0.34, 0.0, 1.0);
	if (shape <= 0.0) {
		return 0.0;
	}
	float puff = textureLod(puff_tex, at, 0.0).r;
	// Small billows only where a pixel can still show them.
	float fine = clamp(1.6 - 0.5 * lod, 0.0, 1.0);
	puff = mix(puff, textureLod(puff_tex, at * 2.9 + 0.4, 0.0).r, 0.54 * fine);
	puff = mix(puff, textureLod(puff_tex, at * 7.7 + 0.7, 0.0).r, 0.36 * fine);
	puff = smoothstep(0.26, 0.64, puff);  // the values crowd round 0.47
	// Firm in the middle, thin and torn to threads at the rim.
	float left = shape - (1.0 - puff) * mix(0.4, 0.68, clamp(h * 2.2, 0.0, 1.0));
	return clamp(left * mix(1.3, 4.2, smoothstep(0.15, 0.75, column)), 0.0, 1.0);
}

// The same from the cube of cloud: the noise on the map says where clouds stand
// and how tall they grow. Large, middling and small billows together are cut by
// what is left of the cloud toward its rim and its top, so that its outline has
// folds of every size. `fine`: with the small ones; `tall` 0 .. 1: how high the
// heaps grow.
float volume_density(vec2 xz, float h, float edge, float tall, float lod, bool fine) {
	float n = cloud_noise(cumulus_tex, xz / cumulus_tile_m, max(lod, 3.0));
	float column = clamp((n - edge + 0.05) / 0.20, 0.0, 1.0);
	if (column <= 0.0) {
		return 0.0;
	}
	// A heap needs moist air all round it: no crumbs alone in the blue.
	column *= smoothstep(edge - 0.16, edge - 0.04, cloud_noise(cumulus_tex, xz / cumulus_tile_m, 5.5));
	float grown = textureLod(cumulus_tex, xz / (cumulus_tile_m * 0.61) + 0.43, 3.0).r;
	// Low clouds of fair weather are flat; the towers stand on broad feet only.
	float top = mix(0.20, mix(0.45, 1.0, smoothstep(0.36, 0.62, grown)), tall);
	top *= mix(0.40, 1.0, smoothstep(0.0, 0.75, column));
	if (h >= top) {
		return 0.0;
	}
	float up = h / top;
	float here = smoothstep(0.0, 0.62, column) * smoothstep(0.0, 0.035, h) * (1.0 - up * up * up);
	vec3 at = vec3(xz.x, h * cumulus_thick_m, xz.y) / cloud_volume_m;
	float big = textureLod(cloud_volume, at, max(lod - 1.0, 0.0)).r;
	// Nothing the small ones add could fill it: done.
	float need = 1.0 - here * cloud_fill;
	if (big * 0.5 + 0.5 <= need) {
		return 0.0;
	}
	float billow = 0.5;
	if (fine) {
		// The air curls the small ones about, or they would stand in rows.
		vec3 on = at * 3.3 + vec3(0.13, 0.57, 0.31) + (big - 0.5) * vec3(0.16, 0.0, -0.13);
		float mid = textureLod(cloud_volume, on, lod).g;
		float small = textureLod(cloud_volume, on * 3.1 + 0.2, lod + 0.3).g;
		float near = clamp(1.5 - 0.5 * lod, 0.0, 1.0);
		billow = mix(mid, mid * 0.62 + small * 0.38, near);
		// Torn and thin below, round heads above.
		billow = mix(1.0 - billow, billow, smoothstep(0.0, 0.16, up));
	}
	float all = mix(big, billow, cloud_eat);
	return clamp((all - need) * cloud_firm * mix(0.55, 1.0, smoothstep(0.0, 0.5, up)), 0.0, 1.0);
}

// `want`: where the noise becomes cloud, and how high the heaps grow.
float cloud_density(vec2 xz, float h, vec2 want, float lod, bool fine) {
	return cloud_volume_m > 0.0 ? volume_density(xz, h, want.x, want.y, lod, fine)
			: cumulus_density(xz, h, want.x, lod);
}

// How strongly light is sent on at an angle with the cosine `c`, 1 on average.
float scatter(float c, float g) {
	return (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * c, 1.5);
}

// The cumulus along `dir`, colour times opacity and opacity.
vec4 cumulus_deep(vec3 dir, vec2 drift, vec2 pixel, vec3 sun_dir, vec3 sun_light, vec3 sky_light,
		vec3 low_light, float cover, float dark, float tall) {
	// Dark clouds close up into one heavy ceiling.
	vec2 want = vec2(cloud_edge(cover), tall);
	want.x -= cloud_volume_m > 0.0 ? 0.30 * smoothstep(0.3, 0.8, dark) : 0.0;
	vec2 slope = dir.xz / (dir.y + 0.05);
	vec2 start = POSITION.xz + drift;
	// Under a closed sky fewer steps do.
	int steps = cloud_volume_m > 0.0 ? int(mix(float(cloud_steps), float(cloud_steps) * 0.55,
			smoothstep(0.3, 0.7, dark))) : cloud_steps;
	float rise = cumulus_thick_m / float(steps);
	float way = rise / (dir.y + 0.05);
	float lod = max(log2(length(slope) * cumulus_height_m * 0.0025 / 11.0), 0.0);
	// Toward the sun, never quite flat, or the light would come from nowhere.
	vec3 to_sun = normalize(vec3(sun_dir.x, max(sun_dir.y, 0.12), sun_dir.z));
	float cos_sun = dot(dir, sun_dir);
	// Clouds send most light on; toward the sun their edges shine. What was
	// sent on more than once forgets its way and loses less.
	vec3 ways = cloud_volume_m > 0.0 ? vec3(mix(scatter(cos_sun, 0.62), scatter(cos_sun, -0.25), 0.55),
			mix(scatter(cos_sun, 0.31), scatter(cos_sun, -0.12), 0.5), 1.0)
			: vec3(0.75 + 1.1 * pow(max(cos_sun, 0.0), 7.0), 0.0, 1.0);
	ways.x = min(ways.x, 2.6);
	vec3 shares = cloud_volume_m > 0.0 ? vec3(0.50, 0.32, 0.26) : vec3(0.75, 0.0, 0.25);
	// Steps toward the sun: short ones first, for the folds between billows.
	float reach = cloud_volume_m > 0.0 ? 42.0 : 70.0;
	vec3 losses = cloud_volume_m > 0.0 ? vec3(1.0, 0.36, 0.11) : vec3(1.0, 0.36, 0.2);
	float jitter = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))) + frame_beat);
	// Far clouds need less: nobody can see the folds.
	bool sharp = lod < 3.2;
	int taps = sharp ? 3 : 2;
	// Brightest round the strike; a little of it goes through all clouds.
	float near_strike = max(dot(dir, normalize(flash_dir)), 0.0);
	vec3 struck = flash_colour * flash * (0.9 * pow(near_strike, 40.0) + 0.35 * pow(near_strike, 7.0) + 0.05);
	vec3 light = vec3(0.0);
	float through = 1.0;
	bool inside = false;
	int i = 0;
	while (i < steps) {
		float h = (float(i) + jitter) / float(steps);
		vec2 xz = start + slope * (cumulus_height_m + h * cumulus_thick_m);
		if (!inside && i % 2 == 0) {
			// Empty air goes by in double steps, without the small billows.
			float ahead = h + 1.0 / float(steps);
			if (cloud_density(xz, h, want, lod, false) <= 0.0 && cloud_density(
					start + slope * (cumulus_height_m + ahead * cumulus_thick_m), ahead, want, lod, false) <= 0.0) {
				i += 2;
				continue;
			}
		}
		i++;
		float d = cloud_density(xz, h, want, lod, sharp);
		inside = d > 0.004;
		if (!inside) {
			continue;
		}
		float veil = 0.0;
		for (int k = 1; k <= taps; k++) {
			vec3 on = to_sun * (reach * float(k * k) * (0.7 + 0.6 * jitter));
			float hk = h + on.y / cumulus_thick_m;
			if (hk < 1.0) {
				veil += cloud_density(xz + on.xz, hk, want, lod + 0.5 * float(k), sharp && k < 3)
						* reach * float(2 * k - 1);
			}
		}
		vec3 deep = exp(-veil * cloud_loss * losses);
		// Two shares: straight light, and what wanders through thick cloud.
		// The thin seam of a cloud sends little back; at full strength it
		// would run round it like a drawn outline.
		float body = mix(0.5, 1.0, smoothstep(0.0, 0.7, d));
		float direct = dot(shares * ways * deep, vec3(body, 1.0, 1.0));
		// The light of the sky reaches less far into the folds.
		float open = cloud_volume_m > 0.0 ? 0.55 + 0.45 * deep.y : 1.0;
		vec3 here = sun_light * cloud_sun * direct + mix(low_light, sky_light, 0.35 + 0.65 * h) * open * cloud_sky;
		// Thin parts let the glow out, thick ones stand dark before it.
		here += struck * (1.15 - 0.85 * smoothstep(0.1, 1.0, d)) * (0.4 + 0.6 * deep.y);
		float stays = exp(-d * cloud_loss * way);
		light += through * (1.0 - stays) * here;
		through *= stays;
		if (through < 0.02) {
			through = 0.0;
			break;
		}
	}
	return vec4(light, 1.0 - through);
}
#endif

// Thin clouds of ice, 0 .. 1: long threads drawn out by the wind up there, in
// wide fields with clear sky between them. `cover` makes the fields wider.
float streaks(vec2 p, float cover) {
	vec2 along = vec2(0.94, 0.34);
	vec2 q = vec2(dot(p, along), dot(p, vec2(-along.y, along.x)));
	vec2 warp = vec2(texture(cirrus_tex, p * 0.31).r, texture(cirrus_tex, p * 0.31 + 0.43).r) - 0.5;
	float field = texture(cirrus_tex, p * 0.083 + 0.17).r;
	float body = texture(cirrus_tex, vec2(q.x * 0.10, q.y * 0.55) + warp * 0.22).r;
	float threads = texture(cirrus_tex, vec2(q.x * 0.21, q.y * 2.3) + warp * vec2(0.3, 0.9)).r;
	float want = mix(0.56, 0.42, clamp(cover, 0.0, 1.0));
	float here = smoothstep(want, want + 0.22, field * 0.45 + body * 0.55);
	return here * mix(0.35, 1.0, smoothstep(0.3, 0.72, threads));
}

#ifdef DEEP_CLOUDS
// Small heaps side by side high up, as sand under shallow water, 0 .. 1:
// fields of them with open sky between.
float cells(vec2 at, float share, float lod) {
	vec2 q = at / 2600.0;
	float wave = textureLod(cirrus_tex, q * 0.21, 1.0).r - 0.5;
	float field = textureLod(cirrus_tex, q * 0.13 + 0.37, 1.0).r;
	q += wave * vec2(0.55, -0.35);
	vec2 along = vec2(q.x * 0.82 + q.y * 0.57, (q.y * 0.82 - q.x * 0.57) * 0.62);
	float heaps = textureLod(cloud_volume, vec3(along.x, 0.31, along.y), lod).g;
	heaps = heaps * 0.7 + 0.3 * textureLod(cloud_volume, vec3(along.x, 0.13, along.y) * 3.1, lod + 1.0).g;
	float want = mix(0.66, 0.36, share);
	float here = smoothstep(want, want + 0.16, field);
	return here * smoothstep(0.62 - 0.34 * here, 0.86 - 0.26 * here, heaps);
}
#endif

// Cloud colour times opacity (rgb) and opacity (a) of both layers along
// `dir`; `in_depth` marches through the cumulus.
vec4 clouds(vec3 dir, vec3 sun_dir, vec3 sun_colour, vec3 zenith, vec3 horizon, float cover,
		float dark, vec4 kind, vec2 pixel, bool in_depth) {
	if (dir.y <= 0.0 || cover + kind.y + kind.z <= 0.0) {
		return vec4(0.0);
	}
	vec2 drift = cloud_offset + cloud_wind * since_t0();
	float fade = smoothstep(0.0, 0.08, dir.y);
	vec2 flat_dir = dir.xz / (dir.y + 0.05);
	// Light: the sun's colour by day, the sky's by night; a warm rim toward a
	// low sun; undersides darker with the weather's darkness.
	float day = smoothstep(-0.12, 0.1, sun_dir.y);
	vec3 lit = mix(zenith * 1.6 + vec3(0.01), sun_colour * 0.9 + horizon * 0.35, day);
	float low_sun = (1.0 - smoothstep(0.05, 0.4, sun_dir.y)) * day;
	float toward = pow(max(dot(dir, sun_dir), 0.0), 6.0);

	// Anchored to world XZ under the eye, so the cumulus matches its ground shadow.
	vec2 uv_ci = (POSITION.xz + flat_dir * cirrus_height_m + drift * cirrus_drift) / cirrus_tile_m;
	float ci_a = kind.y > 0.0 ? streaks(uv_ci, kind.y) * (0.25 + 0.6 * kind.y) * smoothstep(0.0, 0.15, kind.y) * fade : 0.0;
	// High up they still have the sun when the land has lost it.
	float last_sun = (1.0 - smoothstep(0.05, 0.4, sun_dir.y)) * smoothstep(-0.2, -0.02, sun_dir.y);
	vec3 ci_col = lit * 1.05 + sun_colour * last_sun * (0.35 + 0.65 * toward);

#ifdef DEEP_CLOUDS
	if (in_depth) {
		vec3 above = mix(zenith, horizon, 0.3) * (1.0 - 0.45 * dark) * mix(1.6, 0.9, day);
		vec3 sun_light = mix(lit, sun_colour * 1.25, day) * (cloud_volume_m > 0.0 ? pow(1.0 - dark, 1.7) : 1.0 - 0.6 * dark);
		vec3 lamp_dir = sun_dir;
		if (cloud_volume_m > 0.0 && day < 0.5) {
			// The sun's last light goes, then that of the night comes.
			lamp_dir = night_lamp_dir;
			sun_light = (lit * 0.35 + night_lamp * (1.0 - smoothstep(0.0, 0.4, day))) * (1.0 - 0.7 * dark);
		} else if (cloud_volume_m > 0.0) {
			sun_light = mix(lit * 0.35, sun_light, smoothstep(0.5, 0.75, day));
		}
		// A sun at the horizon shines on the clouds from below.
		vec3 below = above * 0.35 + sun_colour * low_sun * (0.10 + 0.55 * toward) * (1.0 - 0.7 * dark);
		if (kind.z > 0.0 && cloud_volume_m > 0.0) {
			vec2 on = POSITION.xz + flat_dir * cells_height_m + drift * 0.6;
			float ce = cells(on, kind.z, max(log2(length(flat_dir) * 1.4), 0.0)) * 0.85 * fade;
			// Thin enough that the sun shines through them; the thick of each greyer.
			vec3 ce_col = lit * mix(1.12, 0.86, ce) + sun_colour * (last_sun * 0.6 + 0.9 * pow(max(dot(dir, sun_dir), 0.0), 24.0) * day);
			ci_col = mix(ci_col * ci_a, ce_col, ce) / max(ci_a + ce - ci_a * ce, 1e-4);
			ci_a = ci_a + ce - ci_a * ce;
		}
		vec4 cu = cover > 0.0 ? cumulus_deep(dir, drift, pixel, lamp_dir, sun_light, above, below, cover, dark, kind.x) : vec4(0.0);
		// Far clouds take on the colour of the air before them.
		float far = length(flat_dir) * cumulus_height_m;
		cu.rgb = mix(horizon * cu.a, cu.rgb, exp(-far / cloud_haze_m));
		// At night the last scraps of a nearly clear sky would look like stones up there.
		cu *= fade * mix(smoothstep(0.16, 0.24, cover), 1.0, smoothstep(0.0, 0.06, day));
		return vec4(cu.rgb + ci_col * ci_a * (1.0 - cu.a), cu.a + ci_a * (1.0 - cu.a));
	}
#endif
	vec2 uv_cu = (POSITION.xz + flat_dir * cumulus_height_m + drift) / cumulus_tile_m;
	vec2 warp = texture(cirrus_tex, uv_cu * 0.5 + 0.37).rg - 0.5;
	uv_cu += warp * 0.06;
	// Small billows eat into the edges of the large shapes.
	float billow = texture(cumulus_tex, uv_cu * 5.3 + 0.21).r - 0.5;
	float base = cloud_noise(cumulus_tex, uv_cu, max(log2(length(flat_dir) * 1.2), 0.0));
	float n = base + billow * 0.2;
	float edge = cloud_edge(cover);
	float cu_a = cloud_amount(n, cover) * fade;
	float thick = smoothstep(edge, edge + 0.3, n);
	// The side toward the sun is lit: there the cloud thins out that way.
	vec2 to_sun = sun_dir.xz / max(sun_dir.y, 0.3) * 0.03;
	float ahead = cloud_noise(cumulus_tex, uv_cu + to_sun, 1.0);
	// A wide step, or the shaded parts would be flat plates with a rim.
	float shade = smoothstep(-0.2, 0.26, ahead - base + billow * 0.34);
	vec3 under = mix(lit * 0.62, mix(zenith, horizon, 0.6) * 0.8, 0.45) * (1.0 - 0.5 * dark);
	float deep = 1.0 - (1.0 - shade * 0.8) * (1.0 - thick * 0.45);
	vec3 cu_col = mix(lit * 1.08, under, deep * smoothstep(0.0, 0.3, thick));
	cu_col += sun_colour * toward * low_sun * (1.0 - thick) * 1.2;

	// Cumulus over cirrus.
	return vec4(cu_col * cu_a + ci_col * ci_a * (1.0 - cu_a), cu_a + ci_a * (1.0 - cu_a));
}

vec3 rotate_about(vec3 v, vec3 axis, float a) {
	return v * cos(a) + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1.0 - cos(a));
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	return vec3(hash13(p), hash13(p + 17.17), hash13(p + 41.41));
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
			mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
			mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

#include "res://shaders/common/sky_worlds.gdshaderinc"

// One layer of stars: a candidate per cell of a 3-D grid, kept with the
// probability `share`, moved onto the sphere; `size` is the radius in radians
// of a middling one, never below about a pixel, or it would flicker. Most are
// faint, a few bright; `glare` gives those a soft halo.
vec3 star_layer(vec3 dir, float cells, float share, float size, float glare, float seed) {
	vec3 cell = floor(dir * cells);
	vec3 h = hash33(cell + seed);
	if (h.x > share) {
		return vec3(0.0);
	}
	vec3 at = normalize(cell + 0.2 + 0.6 * hash33(cell + seed + 5.0));
	float mag = h.y * h.y;
	mag *= mag;
	float d = length(dir - at) / (size * (0.75 + 0.6 * mag));
	float bright = 0.07 + 0.93 * mag;
	// Low stars flicker more: their light comes a long way through the air.
	float twinkle = 1.0 - (0.10 + 0.25 * h.z) * (0.5 + 0.5 * sin(TIME * (2.0 + 5.0 * h.z) + h.z * 40.0));
	vec3 tint = h.z < 0.6 ? mix(vec3(0.62, 0.76, 1.0), vec3(1.0), h.z / 0.6)
			: mix(vec3(1.0), vec3(1.0, 0.68, 0.42), (h.z - 0.6) / 0.4);
	return tint * (exp(-d * d) + glare * mag * exp(-d * 0.9)) * bright * twinkle;
}

// The band of the galaxy at `dir`: colour (rgb) and how dense its stars are.
// Two samples of the cloud noise give clouds of stars and the dark lanes that
// split the band along its middle.
vec4 galaxy(vec3 dir) {
	vec3 n = normalize(milky_normal);
	vec3 u = normalize(cross(n, vec3(0.0, 1.0, 0.0)));
	float along = atan(dot(dir, cross(n, u)), dot(dir, u));
	float off = asin(clamp(dot(dir, n), -1.0, 1.0));
	if (abs(off) > 0.62) {
		return vec4(0.0);
	}
	// 2 and 5 repeats round the sky, so that the ends meet.
	float turn = along / (2.0 * PI);
	float broad = textureLod(cirrus_tex, vec2(turn * 2.0, off * 0.55 + 0.2), 1.0).r;
	float fine = textureLod(cumulus_tex, vec2(turn * 5.0 + off * 0.5, off * 1.0 - turn * 3.0 + 0.6), 0.0).r;
	off += (broad - 0.5) * 0.16;
	float heart = 0.5 + 0.5 * cos(along - milky_heart);
	float wide = exp(-off * off / mix(0.022, 0.05, heart));
	float core = exp(-off * off / 0.0055);
	float glow = (wide * 0.42 + core * mix(0.35, 0.95, heart * heart)) * (0.45 + 1.1 * fine);
	float lane = smoothstep(0.44, 0.70, broad * 0.45 + fine * 0.5 + 0.20 * exp(-off * off / 0.002));
	glow *= 1.0 - 0.82 * lane * smoothstep(0.0, 0.35, wide);
	// Knots and threads inside the clouds of stars.
	float knots = textureLod(cumulus_tex, vec2(turn * 11.0 + off * 1.5, off * 1.7 - turn * 8.0 + 0.3), 0.0).r;
	glow *= 0.62 + 0.95 * smoothstep(0.25, 0.8, knots);
	glow += 0.16 * exp(-off * off / 0.09) * (0.6 + 0.8 * broad);  // a wide faint veil
	// Blue at the edges, violet inside, gold at the heart.
	vec3 tint = mix(vec3(0.16, 0.34, 1.0), vec3(0.62, 0.42, 1.0), smoothstep(0.1, 0.7, wide));
	tint = mix(tint, vec3(1.0, 0.66, 0.42), clamp(core * (0.25 + 0.9 * heart), 0.0, 1.0));
	// Glowing gas: rose near the heart, teal farther out.
	float gas = smoothstep(0.42, 0.68, broad * 0.35 + knots * 0.65) * wide;
	tint = mix(tint, mix(vec3(0.10, 0.80, 0.85), vec3(1.0, 0.22, 0.50), heart), 0.6 * gas);
	return vec4(tint * glow * milky_intensity, glow);
}

// A shooting star now and then: a bright head that draws a thin tail.
vec3 meteor(vec3 dir) {
	float slot = floor(TIME / meteor_every_s);
	vec3 h = hash33(vec3(slot, 7.0, 3.0));
	vec3 k = hash33(vec3(slot, 19.0, 11.0));
	float t = TIME - slot * meteor_every_s - k.x * meteor_every_s * 0.7;
	float life = 0.45 + 0.6 * k.y;
	if (h.x > meteor_chance || t < 0.0 || t > life) {
		return vec3(0.0);
	}
	float az = h.y * 2.0 * PI;
	vec3 from = normalize(vec3(cos(az), 0.45 + 0.9 * h.z, sin(az)));
	vec3 way = normalize(cross(from, normalize(vec3(k.z - 0.5, 0.35, h.x - 0.3))));
	way *= way.y > 0.0 ? -1.0 : 1.0;
	vec3 head = normalize(from + way * t * 0.55);
	vec3 off = dir - head;
	float behind = -dot(off, way);
	float side = length(off + way * behind);
	float tail = 0.05 + 0.13 * smoothstep(0.0, 0.3, t);
	float line = exp(-pow(side / 0.0011, 2.0)) * step(0.0, behind) * pow(max(1.0 - behind / tail, 0.0), 2.0);
	float spark = exp(-dot(off, off) / (0.0022 * 0.0022));
	return mix(vec3(0.75, 0.95, 0.9), vec3(1.0, 0.85, 0.65), k.z) * (line + spark)
			* sin(PI * t / life) * 1.6;
}

vec4 far_sky(vec3 dir) {
	vec2 at = vec2(atan(dir.x, dir.z) / (2.0 * PI) + 0.5, acos(clamp(dir.y, -1.0, 1.0)) / PI);
	vec3 c = textureLod(deep_sky, at, 0.0).rgb;
	return vec4(c * deep_sky_light, clamp(dot(c, vec3(0.9)), 0.0, 1.0));
}

// The stars and, in `band`, what glows behind them.
vec3 night(vec3 dir, out vec3 band) {
	vec4 g = deep_sky_light > 0.0 ? far_sky(dir) : galaxy(dir);
	band = g.rgb;
	vec3 out_c = vec3(0.0);
	vec4 share = mix(star_still, vec4(1.0), view_turn) * star_intensity;
	out_c += star_layer(dir, 13.0, 0.10, 0.0017, 0.10, 0.0) * share.x * 3.4;
	out_c += star_layer(dir, 40.0, 0.09, 0.0011, 0.05, 31.0) * share.y * 1.3;
	out_c += star_layer(dir, 95.0, 0.16, 0.0009, 0.0, 53.0) * share.z * 0.55;
	out_c += star_layer(dir, 190.0, 0.06 + 0.75 * g.a, 0.0008, 0.0, 67.0) * share.w * 0.34;
	return out_c;
}

// Threads that run along the glow band: thin bright lines with wider dark
// gaps, `per` of them across a sigma, that drift slowly along and wander.
float glow_threads(float across, float t_rad, float per, float speed, float seed) {
	float wander = noise3(vec3(t_rad * 3.0, TIME * speed, seed)) * 1.5;
	float n = noise3(vec3(across * per + wander, t_rad * 1.6 - TIME * speed, seed + 9.0));
	float line = 1.0 - abs(2.0 * n - 1.0);
	float lit = noise3(vec3(across * 0.7, t_rad * 4.0 + TIME * speed * 2.0, seed + 20.0));
	return line * line * smoothstep(0.15, 0.8, lit);
}

// The glow band: across, a Gaussian of glow_sigma from the great circle's
// plane that wanders a little on its way; along, from the bright end (t = 0,
// horizon at glow_azimuth) over the zenith to the far end (t = 1),
// brightness falls from glow_end_gain to 1. Threads run along it. At the
// bright end it does not wander: there it points the way.
vec3 glow(vec3 dir, float strength) {
	vec3 end_dir = vec3(sin(glow_azimuth), 0.0, -cos(glow_azimuth));
	vec3 n = normalize(cross(vec3(0.0, 1.0, 0.0), end_dir));
	float off = asin(clamp(dot(dir, n), -1.0, 1.0));
	float t_rad = atan(dir.y, dot(dir, end_dir));
	if (dir.y < 0.0 || t_rad < glow_end_elev || abs(off) > glow_sigma * 5.0) {
		return vec3(0.0);
	}
	float t = t_rad / PI;
	float bend = noise3(vec3(t_rad * 2.0, TIME * glow_scroll.x, 3.0)) - 0.5;
	bend += 0.4 * (noise3(vec3(t_rad * 6.0, TIME * glow_scroll.y, 7.0)) - 0.5);
	float x = off / glow_sigma + bend * glow_wander * smoothstep(0.0, 0.7, t_rad);
	float across = exp(-0.5 * x * x);
	float threads = 0.7 * glow_threads(x, t_rad, 2.3, glow_scroll.x, 1.0);
	threads += 0.35 * glow_threads(x, t_rad, 5.0, glow_scroll.y, 5.0);
	float gain = mix(glow_end_gain, 1.0, t);
	vec3 colour = mix(glow_centre, glow_edge, clamp(abs(x) * 0.5, 0.0, 1.0));
	float cut = smoothstep(glow_end_elev, glow_end_elev + 0.02, t_rad);
	float body = across * mix(1.0, 0.4 + 1.7 * threads, glow_thread_share);
	return colour * body * gain * glow_intensity * strength * cut;
}

// Light of the sun sent back by falling drops: red outside, violet inside, the
// sky inside it a little brighter; a second bow farther out, the other way round.
vec3 bow(float x) {
	vec3 c = exp(-pow((vec3(x) - vec3(0.86, 0.52, 0.20)) / vec3(0.20, 0.19, 0.21), vec3(2.0)));
	return c + vec3(0.30, 0.0, 0.0) * exp(-pow((x - 0.02) / 0.10, 2.0));
}

vec3 rainbow(vec3 dir, vec3 sun_dir) {
	float a = degrees(acos(clamp(-dot(dir, sun_dir), -1.0, 1.0)));
	vec3 c = bow((a - 40.0) / 2.6) * smoothstep(39.0, 40.4, a) * smoothstep(43.4, 42.2, a);
	c += bow((54.6 - a) / 4.2) * 0.32 * smoothstep(49.6, 51.0, a) * smoothstep(55.4, 53.8, a);
	c += vec3(0.05) * smoothstep(41.0, 30.0, a);
	return c * 0.46 * smoothstep(0.0, 0.10, sun_dir.y);
}

// The moon: a sphere seen as a disc, lit from the sun's direction.
vec4 moon(vec3 dir, vec3 moon_dir, vec3 sun_dir) {
	float r = radians(moon_radius_deg);
	vec3 right = normalize(cross(abs(moon_dir.y) < 0.99 ? vec3(0, 1, 0) : vec3(1, 0, 0), moon_dir));
	vec3 up = cross(moon_dir, right);
	vec2 uv = vec2(dot(dir, right), dot(dir, up)) / r;
	float rr = dot(uv, uv);
	if (dot(dir, moon_dir) <= 0.0 || rr >= 1.0) {
		return vec4(0.0);
	}
	// Normal of the visible face (it points back toward the viewer); the
	// sun is far enough that its direction is the same from the moon.
	vec3 n = uv.x * right + uv.y * up - sqrt(1.0 - rr) * moon_dir;
	float lit = max(dot(n, sun_dir), 0.0);
	// Dark plains with soft shores, and fine bright ground between.
	vec3 ball = vec3(uv, sqrt(1.0 - rr));
	float plains = noise3(ball * 2.3 + 3.1) * 0.65 + noise3(ball * 5.7 + 8.3) * 0.35;
	float ground = mix(0.5, 0.95, smoothstep(0.38, 0.62, plains));
	vec3 surface = moon_albedo * ground * (0.86 + 0.28 * noise3(ball * 15.0));
	float edge = smoothstep(1.0, 0.97, rr);
	return vec4(surface * lit * moon_intensity, edge);
}

void sky() {
	float w = blend_w();
	vec3 zenith = mix(prev_zenith, next_zenith, w);
	vec3 horizon = mix(prev_horizon, next_horizon, w);
	vec3 horizon_sun = mix(prev_horizon_sun, next_horizon_sun, w);
	vec3 sun_colour = mix(prev_sun_colour, next_sun_colour, w);
	vec3 sun_dir = normalize(mix(prev_sun_dir, next_sun_dir, w));
	vec3 moon_dir = normalize(mix(prev_moon_dir, next_moon_dir, w));
	float star_fade = mix(prev_stars, next_stars, w);
	float star_angle = mix(prev_star_angle, next_star_angle, w);
	float cover = mix(prev_cloud_cover, next_cloud_cover, w);
	float dark = mix(prev_cloud_darkness, next_cloud_darkness, w);
	float glow_strength = mix(prev_glow, next_glow, w);
	vec4 kind = mix(prev_cloud_kind, next_cloud_kind, w);

	vec3 dir = EYEDIR;
	float pixel = max(length(fwidth(dir)) * 0.6, 1e-5);
#ifdef DEEP_CLOUDS
	if (AT_HALF_RES_PASS) {
		vec4 half_c = clouds(dir, sun_dir, sun_colour, zenith, horizon, cover, dark, kind,
				FRAGCOORD.xy, !AT_CUBEMAP_PASS);
		COLOR = half_c.rgb;
		ALPHA = half_c.a;
	} else {
#endif
	vec2 view_h = normalize(dir.xz + vec2(1e-5));
	vec2 sun_h = normalize(sun_dir.xz + vec2(1e-5));
	float up = max(dir.y, 0.0);
	// Without an end anywhere: in a dark sky one would see it as a line.
	float toward_sun = pow(max(0.5 + 0.5 * dot(view_h, sun_h), 0.0), 8.0);
	// The afterglow of a sun that is down lies low over the land.
	toward_sun *= exp(-up * 7.0 * smoothstep(0.0, -0.2, sun_dir.y));
	vec3 h_col = mix(horizon, horizon_sun, toward_sun);
	vec3 col = mix(h_col, zenith, pow(up, 0.5));
	if (dir.y < 0.0) {
		col = h_col * mix(1.0, 0.35, smoothstep(0.0, 0.3, -dir.y));
	}

	float cos_sun = dot(dir, sun_dir);
	float ang = acos(clamp(cos_sun, -1.0, 1.0));
	float halo = exp(-pow(ang / radians(sun_halo_deg), 2.0)) * 0.6;
	col += sun_colour * halo * smoothstep(-0.1, 0.05, sun_dir.y);

	vec3 air = col;
	vec3 starless = col;
	if (!AT_CUBEMAP_PASS && star_fade > 0.0 && dir.y > -0.05) {
		vec3 star_dir = rotate_about(dir, normalize(pole), -star_angle);
		vec3 band;
		vec3 stars = night(star_dir, band);
		starless += band * star_fade;
		col = starless + (stars + meteor(dir)) * star_fade;
		col += air_glow * air_glow_intensity * star_fade * exp(-pow((dir.y - 0.10) / 0.13, 2.0));
	}

	// The air shines in front of the moon: its dark side hides the stars, but
	// it is never darker than the sky around it.
	float hidden = 0.0;
	if (world_count > 0) {
		// Clouds are not drawn down to the horizon; a closed sky hides what is there.
		float seen = 1.0 - smoothstep(0.5, 0.9, cover) * (1.0 - smoothstep(0.08, 0.2, dir.y));
		// Through the gaps of a storm they would look like fires.
		seen *= 1.0 - smoothstep(0.35, 0.7, dark);
		if (seen > 0.0) {
			col = mix(col, with_worlds(col, starless, air, dir, w, sun_dir, normalize(pole), star_angle, pixel, hidden), seen);
			hidden *= seen;
			if (AT_CUBEMAP_PASS) {
				// The land gets its light from the whole sky: a world that stands
				// large in it takes none of that away.
				col = max(col, air);
			}
		}
	} else {
		vec4 m = moon(dir, moon_dir, sun_dir);
		col = mix(col, air + m.rgb, m.a * step(0.0, moon_dir.y + 0.02));
	}

	float sun_r = radians(sun_radius_deg);
	float disc = smoothstep(sun_r + pixel, sun_r - pixel, ang) * (1.0 - hidden);
	if (disc > 0.0) {
		// Toward its edge one looks less deep into the sun: darker and redder.
		float mu = sqrt(max(1.0 - ang * ang / (sun_r * sun_r), 0.0));
		vec3 face = vec3(1.0) - SUN_EDGE * (1.0 - mu);
		// Low down the air takes so much of it that one can look at it.
		float strong = sun_intensity * mix(0.07, 1.0, smoothstep(0.0, 0.3, sun_dir.y));
		col += sun_colour * face * strong * disc * smoothstep(-0.03, 0.0, dir.y);
	}

#ifdef DEEP_CLOUDS
	vec4 c = HALF_RES_COLOR;
#else
	vec4 c = clouds(dir, sun_dir, sun_colour, zenith, horizon, cover, dark, kind, vec2(0.0), false);
#endif
	col = col * (1.0 - c.a) + c.rgb;
	if (kind.w > 0.0 && dir.y > -0.02) {
		col += rainbow(dir, sun_dir) * sun_colour * kind.w * (1.0 - dark * 0.6);
	}
	// Clouds drift in front of it, but it still glows through an overcast.
	if (!AT_CUBEMAP_PASS && glow_strength > 0.0) {
		col += glow(dir, glow_strength) * (1.0 - glow_cloud_loss * c.a);
	}

	if (AT_CUBEMAP_PASS) {
		col += ambient_floor;
	}

	COLOR = col;
#ifdef DEEP_CLOUDS
	}
#endif
}
