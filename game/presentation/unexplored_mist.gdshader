// PROTOTYPE: low mist over made-up unexplored land
// (presentation/world/world_mist_prototype.gd). Marches through a box around the map
// and stops at whatever solid thing the pixel shows, so the mist stands in the world
// and not on the screen. Nothing is kept between frames: no trails.
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
// R: an even surface over the ground that also spans hollows, G: the ground itself,
// smoothed, B: distance outside the map's hull, A: share of the mist that always lies
// in the ravine and thinly behind it.
uniform sampler2D ground_map : filter_linear, repeat_disable;
// R: the lower surface of the ravine's own mist, G: distance inside the map to its edge,
// B: the highest mist surface within LONG_STEP, so that no step jumps over a plateau.
uniform sampler2D ravine_map : filter_linear, repeat_disable;
// Distance outside the land the player has seen, R: before the last change, G: after.
uniform sampler2D seen_map : filter_linear, repeat_disable;
uniform sampler3D noise_map : filter_linear, repeat_enable;
uniform vec2 map_from;
uniform vec2 map_size;
uniform vec3 box_from;
uniform vec3 box_to;
uniform vec3 to_sun;
uniform float clock = 0.0;
uniform float amount = 1.0;  // 0..1, for switching softly
uniform float change = 1.0;  // 0..1, from before to after

uniform float thickness = 1.4;
uniform float ravine_thickness = 0.95;
uniform float strength = 2.5;
uniform vec3 shade_color : source_color = vec3(0.21, 0.235, 0.32);
uniform vec3 light_color : source_color = vec3(0.49, 0.54, 0.625);

const int MOST_STEPS = 110;
const float LONG_STEP = 2.0;
const float SHORT_STEP = 0.4;  // thinner than any mist
const float EDGE_FROM = 0.35;
const float EDGE_WIDTH = 2.5;
const float WANDER = 1.9;

// Large veils and finer streaks, drifting different ways and slowly rolling over.
vec3 along_drift(vec3 p) {
	return vec3(p.x * 0.8 + p.z * 0.6, p.y * 1.5, p.z * 0.8 - p.x * 0.6);
}

float stretched(float n) {
	return clamp((n - 0.5) * 1.7 + 0.5, 0.0, 1.0);
}

float large_veils(vec3 a) {
	return stretched(texture(noise_map, a * 0.062 + clock * vec3(0.0042, -0.0030, 0.0018)).r);
}

float streaks(vec3 p, vec3 a, float large) {
	// Drawn out along the drift, and bent by the large veils.
	vec3 b = vec3(a.x * 0.13, p.y * 0.34, a.z * 0.31) + (large - 0.5) * vec3(0.3, 0.12, 0.53);
	return stretched(texture(noise_map, b + clock * vec3(0.0085, -0.0055, 0.0030)).r);
}

// `skip` is how far the ray can go on without missing mist, when there is none here.
float density_at(vec3 p, out float skip, out float lit) {
	lit = 0.0;
	vec2 uv = (p.xz - map_from) / map_size;
	vec4 ground = texture(ground_map, uv);
	vec3 ravine = texture(ravine_map, uv).rgb;
	if (p.y > ground.r + thickness * 1.3) {
		skip = p.y > ravine.b + thickness * 1.3 ? LONG_STEP : SHORT_STEP;
		return 0.0;
	}
	skip = 0.0;
	vec2 seen = texture(seen_map, uv).rg;
	float unseen = mix(seen.r, seen.g, change);
	// Well inside known land.
	if (min(EDGE_FROM - WANDER * 0.5 - unseen, ravine.g - 0.4) > 0.0) {
		skip = SHORT_STEP;
		return 0.0;
	}
	vec3 a = along_drift(p);
	float large = large_veils(a);
	float wander = (large - 0.5) * WANDER;
	float hiding = smoothstep(EDGE_FROM, EDGE_WIDTH, unseen + wander) * (1.0 - smoothstep(1.2, 6.5, ground.b + wander));
	float cover = max(hiding, ground.a);
	if (cover <= 0.001) {
		return 0.0;
	}
	// Where it gives way it sinks as well as thins.
	float top = mix(ravine_thickness * (0.45 + 1.1 * large), thickness * (0.7 + 0.6 * large), hiding) * mix(0.25, 1.0, cover);
	float depth = top + mix(ravine.r, ground.r, hiding) - p.y;
	if (depth <= 0.0) {
		return 0.0;
	}
	float fine = streaks(p, a, large);
	float body = smoothstep(0.0, 0.75, depth);
	float hollow = smoothstep(0.05, 0.9, ground.r - ground.g);
	float torn = smoothstep(0.12, 0.74, 0.42 * large + 0.58 * fine + 0.14 * body + 0.14 * hollow - 0.45 * (1.0 - cover));
	// Over unseen land the veils are its relief, not holes in it.
	torn = mix(torn, 1.0, 0.62 * hiding * hiding);
	// Pale on top, darker inside and on the side away from the sun.
	float rise = large - large_veils(along_drift(vec3(p.x + to_sun.x * 0.9, p.y, p.z + to_sun.z * 0.9)));
	lit = clamp(0.16 + 0.62 * exp(-1.5 * depth) + 0.9 * rise + 0.6 * (fine - 0.45), 0.0, 1.0);
	return body * torn * cover * mix(0.85, 1.35, hollow);
}

void fragment() {
	float raw = texture(depth_texture, SCREEN_UV).r;
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(raw, 1e-7), 1.0);
	float solid = length(seen.xyz / seen.w);
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 dir = normalize((INV_VIEW_MATRIX * vec4(seen.xyz / seen.w, 0.0)).xyz);
	vec3 a = (box_from - eye) / dir;
	vec3 b = (box_to - eye) / dir;
	vec3 near = min(a, b);
	vec3 far = max(a, b);
	float t = max(max(near.x, max(near.y, near.z)), 0.0);
	float end = min(min(far.x, min(far.y, far.z)), solid);
	if (t >= end) {
		discard;
	}
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float clear = 1.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < MOST_STEPS && t < end; i++) {
		// Each sample sits at the pixel's own place within its step, or the steps show
		// as stripes.
		float stride = 0.08 + 0.021 * t;
		vec3 p = eye + dir * (t + jitter * stride);
		float skip;
		float lit;
		float d = density_at(p, skip, lit);
		if (d > 0.002) {
			float through = exp(-d * strength * min(stride, end - t) * 1.6);
			sum += clear * (1.0 - through) * mix(shade_color, light_color, lit);
			clear *= through;
			if (clear < 0.02) {
				break;
			}
		} else {
			stride = max(stride, skip);
		}
		t += stride;
	}
	float alpha = 1.0 - clear;
	if (alpha < 0.002) {
		discard;
	}
	ALBEDO = sum / alpha;
	ALPHA = alpha * amount;
}
