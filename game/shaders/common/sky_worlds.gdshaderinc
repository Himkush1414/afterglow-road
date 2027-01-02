// Other worlds in the sky: planets, with or without rings, and moons. Each is
// a true ball seen from its middle distance, lit by the sun from where the sun
// is, with its own face turning under the light. SkyWorlds hands over where
// they are; the last in the list is the nearest.

const int WORLDS_MOST = 12;

uniform int world_count = 0;
// Unit vector to the world (xyz) and how far it has turned about itself (w,
// radians), for the last and the coming game minute.
uniform vec4 prev_worlds[WORLDS_MOST];
uniform vec4 next_worlds[WORLDS_MOST];
// Seen radius (radians), layer of its face (-1, -2 ..: a large one), how much of a gas ball it is
// (0 rock .. 1 gas), and how much light it sends back.
uniform vec4 world_shape[WORLDS_MOST];
// Its axis in star space (xyz) and how rough the ground is (w; below 0: open
// water on it shines that much, where its face is opaque).
uniform vec4 world_axis[WORLDS_MOST];
// Colour of its air (linear), and the outer edge of its rings in radii (w; 0:
// no rings).
uniform vec4 world_air[WORLDS_MOST];
// How near it is, 0..1: a near world stands before the blue of the day and
// turns more of its lit side to us.
uniform float world_near[WORLDS_MOST];
uniform sampler2DArray world_faces : source_color, filter_linear_mipmap, repeat_enable;
// Faces of the large worlds (layers below 0), finer than the others.
uniform sampler2DArray world_large : source_color, filter_linear_mipmap, repeat_enable;
uniform float world_large_across = 2048.0;
uniform sampler2D world_rings : source_color, filter_linear_mipmap, repeat_disable;
// Where the rings begin, in radii.
uniform float ring_from = 1.24;
// Strength of their light by day and at night, when eyes are used to the dark.
uniform float world_day = 0.4;
uniform float world_night = 0.55;
// The same by day for a near one, and how much of the blue before it goes.
uniform float world_near_day = 1.0;
uniform float world_near_clear = 0.7;
// How much the air low over the land hides of them, and how it reddens them.
uniform float world_haze = 0.09;
uniform vec3 world_redden = vec3(0.75, 1.0, 1.45);

// Face number `layer` at `uv`.
vec4 world_face(vec2 uv, float layer, float lod) {
	return layer < 0.0 ? textureLod(world_large, vec3(uv, -1.0 - layer), lod) : textureLod(world_faces, vec3(uv, layer), lod);
}

float ring_lod(float pixel, float size, float slant, float outer) {
	float across = pixel / (size * max(slant, 0.05)) / (outer - ring_from);
	return max(log2(across * 1024.0), 0.0);
}

// The world `i` along `dir`: colour times opacity, and opacity. `pixel` is the
// angle one pixel covers. `hides`: how much of the sky behind is gone; a little
// more than the ball, or stars at its rim would look like bumps. `sunlit`: how
// much of the sun this spot of it has.
vec4 world_at(int i, vec3 dir, float w, vec3 sun_dir, vec3 pole_dir, float turned, float pixel,
		out float hides, out float sunlit) {
	hides = 0.0;
	sunlit = 0.0;
	vec3 c = normalize(mix(prev_worlds[i].xyz, next_worlds[i].xyz, w));
	float s = world_shape[i].x;
	float outer = world_air[i].w;
	float gas = world_shape[i].z;
	// The chord between the two directions: exact for small angles too.
	float ang = 2.0 * asin(min(length(dir - c) * 0.5, 1.0));
	if (ang > s * max(outer, 1.06) + pixel) {
		return vec4(0.0);
	}
	vec3 axis = rotate_about(world_axis[i].xyz, pole_dir, turned);
	float size = sin(s);
	vec3 col = vec3(0.0);
	float a = clamp((s - ang) / pixel + 0.5, 0.0, 1.0);
	float b = dot(dir, c);
	hides = clamp((s - ang) / pixel + 3.0, 0.0, 1.0);
	float hit = b - sqrt(max(b * b - (1.0 - size * size), 0.0));
	// A ball lit straight from behind us looks flat. Large worlds are then lit a
	// little from the side, so that one sees how round they are.
	vec3 side = normalize(cross(pole_dir, c));
	sun_dir = normalize(sun_dir + side * gas * 1.15 * smoothstep(0.2, -0.8, dot(c, sun_dir)));
	// Seen from so near, the sun would often show only a sickle of it.
	sun_dir = normalize(sun_dir - c * 0.75 * world_near[i]);
	float sunny_side = dot(c, sun_dir);
	if (a > 0.0) {
		vec3 n = normalize(dir * hit - c);
		float mu = clamp(-dot(n, dir), 0.02, 1.0);
		vec3 east = normalize(cross(axis, n) + vec3(1e-6));
		vec3 north = cross(n, east);
		vec3 x0 = normalize(cross(axis, abs(axis.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)));
		vec3 z0 = cross(x0, axis);
		float spin = mix(prev_worlds[i].w, next_worlds[i].w, w);
		vec2 uv = vec2(atan(dot(n, x0), dot(n, z0)) / (2.0 * PI) + 0.5 - spin / (2.0 * PI),
				acos(clamp(dot(n, axis), -1.0, 1.0)) / PI);
		// So many points round the ball; toward the rim they crowd together.
		float across = world_shape[i].y < 0.0 ? world_large_across : 1024.0;
		float lod = max(log2(pixel / size * across / (2.0 * PI)) - 0.5 * log2(mu) - 0.35, 0.0);
		vec4 face = world_face(uv, world_shape[i].y, lod);
		vec3 ground = n;
		float rough = world_axis[i].w;
		if (rough > 0.0) {
			float step_uv = exp2(lod) / across;
			float cosl = max(sqrt(1.0 - pow(dot(n, axis), 2.0)), 0.08);
			float e = world_face(uv + vec2(step_uv, 0.0), world_shape[i].y, lod).a;
			float u = world_face(uv - vec2(0.0, step_uv), world_shape[i].y, lod).a;
			float run = step_uv * 2.0 * PI;
			ground = normalize(n - rough * 0.06 * (east * (e - face.a) / (run * cosl)
					+ north * (u - face.a) / run));
		}
		float straight = dot(n, sun_dir);
		// Ground goes dark at once where the sun sets; clouds fade slowly.
		float rock = pow(max(dot(ground, sun_dir), 0.0), 0.75) * smoothstep(-0.03, 0.04, straight);
		float soft = pow(clamp((straight + 0.16) / 1.16, 0.0, 1.0), 1.35);
		float light = mix(rock, soft * mix(0.30, 1.0, pow(mu, 0.6)), gas);
		if (outer > 0.0) {
			// The rings throw their shadow on the ball.
			float down = dot(sun_dir, axis);
			float way = -dot(n, axis) / (abs(down) > 1e-3 ? down : 1e-3);
			if (way > 0.0) {
				float rho = length(n + sun_dir * way);
				float at = (rho - ring_from) / (outer - ring_from);
				if (at > 0.0 && at < 1.0) {
					light *= 1.0 - 0.8 * textureLod(world_rings, vec2(at, 0.5), 3.0).a;
				}
			}
		}
		sunlit = smoothstep(0.0, 0.30, light) * a;
		col = face.rgb * light;
		if (rough < 0.0) {
			// The sun on its seas.
			float glint = max(dot(reflect(dir, n), sun_dir), 0.0);
			col += vec3(1.0, 0.94, 0.84) * (pow(glint, 90.0) * 0.55 + pow(glint, 14.0) * 0.10)
					* -rough * face.a * smoothstep(0.0, 0.2, straight);
		}
		// Its own air: a thin bright seam where one looks along it.
		float seam = pow(1.0 - mu, 3.5) * smoothstep(-0.25, 0.55, straight);
		col += world_air[i].rgb * seam * mix(0.55, 1.0, gas);
		col *= a;
	}
	// The glow of its air just outside the ball.
	if (a < 1.0 && gas > 0.0) {
		vec3 n = normalize(dir - c * b);
		float over = max(ang - s, 0.0) / s;
		col += world_air[i].rgb * (1.0 - a) * gas * 0.30 * exp(-over * 45.0)
				* smoothstep(-0.2, 0.7, dot(n, sun_dir) + 0.4 * max(-sunny_side, 0.0));
	}
	if (outer > 0.0) {
		float facing = dot(dir, axis);
		float way = dot(c, axis) / (abs(facing) > 1e-4 ? facing : 1e-4);
		vec3 p = (dir * way - c) / size;
		float at = (length(p) - ring_from) / (outer - ring_from);
		if (way > 0.0 && at > 0.0 && at < 1.0 && (a <= 0.0 || way < hit)) {
			vec4 ring = textureLod(world_rings, vec2(at, 0.5), ring_lod(pixel, size, abs(facing), outer));
			// Lit from the other side only a little light comes through.
			float lit = facing * dot(sun_dir, axis) < 0.0 ? 1.0 : 0.35;
			// The ball throws its shadow on them.
			float behind = dot(p, sun_dir);
			float off = length(p - sun_dir * behind);
			lit *= behind < 0.0 ? smoothstep(0.985, 1.03, off) : 1.0;
			col = mix(col, ring.rgb * lit * 0.95, ring.a);
			a = mix(a, 1.0, ring.a);
		}
	}
	hides = max(hides, a);
	return vec4(col * world_shape[i].w, a);
}

// Puts all worlds before `col`, which already has the stars; `starless` is the
// same without them, and `air` the sky alone: it shines in front of a world as
// it does in front of the moon. `taken`: how much of what is behind is hidden.
vec3 with_worlds(vec3 col, vec3 starless, vec3 air, vec3 dir, float w, vec3 sun_dir, vec3 pole_dir, float turned,
		float pixel, out float taken) {
	taken = 0.0;
	if (dir.y < -0.05) {
		return col;
	}
	float day = smoothstep(-0.14, 0.12, sun_dir.y);
	vec3 clear = exp(-world_redden * world_haze / (max(dir.y, 0.0) + 0.03));
	for (int i = 0; i < world_count; i++) {
		float hides;
		float sunlit;
		vec4 b = world_at(i, dir, w, sun_dir, pole_dir, turned, pixel, hides, sunlit);
		// Before another world there are no stars to hide.
		float strength = mix(world_night, mix(world_day, world_near_day, world_near[i]), day);
		// Only the lit side keeps the blue of the day back: no dark hole in the sky.
		vec3 before = air * (1.0 - world_near_clear * world_near[i] * day * sunlit * clear.g);
		col = mix(mix(col, starless, hides * (1.0 - taken)), before, b.a) + b.rgb * clear * strength;
		taken = max(taken, b.a);
	}
	return col;
}
