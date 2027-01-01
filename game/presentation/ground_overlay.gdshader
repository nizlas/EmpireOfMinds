// Lines and tints drawn on copies of the terrain's own top triangles
// (presentation/world/world_ground_overlay.gd). UV.x is the ground distance to
// the outline this mesh belongs to. The vertex is pulled slightly toward the
// camera along its own view ray: the picture does not move, but the overlay
// wins the depth test against the identical terrain triangle.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

const float DEPTH_PULL = 0.0015;
const vec3 RIM_COLOR = vec3(0.015, 0.012, 0.025);

// 0 = hex grid, 1 = realm border (COLOR = owner), 2 = selected city,
// 3 = how far the selected unit can go, 4 = the way it would take,
// 5 = the ring around what is selected, 6 = the one around what would be attacked.
uniform int kind = 0;
// Ground-plane tile centres from where the unit stands to where it would go.
uniform vec2 route[32];
uniform int route_points = 0;
uniform vec2 ring_centre;
uniform float ring_shown = 1.0;
const float SELECTION_RING = 0.6;

varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;  // the overlay stands at the world's origin
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * (1.0 - DEPTH_PULL);
}

void fragment() {
	float d = UV.x;
	float px = max(fwidth(d), 1e-5);
	if (kind == 0) {
		// Half a line on each side of the edge; at least about a pixel wide.
		float half_width = max(0.009, 0.6 * px);
		ALBEDO = vec3(0.03, 0.03, 0.04);
		ALPHA = 0.5 * (1.0 - smoothstep(half_width - 0.5 * px, half_width + 0.5 * px, d));
	} else if (kind == 1) {
		float line = min(max(0.05, 3.0 * px), 0.11);
		float in_line = 1.0 - smoothstep(line - 0.5 * px, line + 0.5 * px, d);
		float rim = 0.8 * (1.0 - smoothstep(line + 0.03, line + 0.13, d));
		ALBEDO = mix(RIM_COLOR, COLOR.rgb, in_line);
		ALPHA = mix(rim, 0.97, in_line);
	} else if (kind == 3) {
		float from_line = abs(d - 0.16);
		float half_line = clamp(1.4 * px, 0.014, 0.04);
		float in_line = 1.0 - smoothstep(half_line - 0.5 * px, half_line + 0.5 * px, from_line);
		float rim = 0.45 * (1.0 - smoothstep(half_line, half_line + 0.035, from_line));
		ALBEDO = mix(RIM_COLOR, vec3(1.0, 0.62, 0.16), in_line);
		ALPHA = mix(rim, 0.95, in_line);
	} else if (kind == 4) {
		const float RING = 0.52;
		const float DASH = 0.36;
		float gpx = max(length(fwidth(ground)) * 0.7, 1e-5);
		float across = 1e5;
		float along = 0.0;
		float before = 0.0;
		for (int i = 0; i < route_points - 1; i++) {
			vec2 leg = route[i + 1] - route[i];
			float len = length(leg);
			float t = clamp(dot(ground - route[i], leg) / (len * len), 0.0, 1.0);
			float away = distance(ground, route[i] + leg * t);
			if (away < across) {
				across = away;
				along = before + t * len;
			}
			before += len;
		}
		float from_end = distance(ground, route[max(route_points - 1, 0)]);
		float line = clamp(2.6 * gpx, 0.035, 0.075);
		// A dash as a capsule: distance to its middle stretch.
		float in_dash = max(abs(mod(along, DASH) - 0.5 * DASH) - 0.25 * DASH + line, 0.0);
		float d_dash = along > SELECTION_RING + 0.5 * DASH && from_end > RING + 0.5 * DASH ? length(vec2(across, in_dash)) : 1e5;
		float d_line = min(d_dash, abs(from_end - RING));
		float in_line = 1.0 - smoothstep(line - 0.5 * gpx, line + 0.5 * gpx, d_line);
		float rim = 0.55 * (1.0 - smoothstep(line, line + 0.05, d_line));
		float inside = 0.14 * (1.0 - smoothstep(RING - gpx, RING, from_end));
		ALBEDO = mix(mix(RIM_COLOR, vec3(1.0, 0.62, 0.16), step(rim, inside)), vec3(1.0, 0.8, 0.42), in_line);
		ALPHA = mix(max(rim, inside), 0.97, in_line);
	} else if (kind == 5 || kind == 6) {
		// A thin gold ring that glows outward, with two fine woven threads inside it.
		// A light wanders slowly around both. Around a target: red, with points that
		// close in on it in place of the threads.
		vec2 out_from = ground - ring_centre;
		float gpx = max(length(fwidth(ground)) * 0.7, 1e-5);
		float r = length(out_from);
		float turn = atan(out_from.y, out_from.x);
		float line = clamp(1.5 * gpx, 0.018, 0.045);
		float from_ring = abs(r - SELECTION_RING);
		float in_ring = 1.0 - smoothstep(line - 0.5 * gpx, line + 0.5 * gpx, from_ring);
		float glow = exp(-max(from_ring - line, 0.0) * (r > SELECTION_RING ? 16.0 : 30.0));
		float weave = 0.035 * cos(9.0 * turn);
		float thread = min(abs(r - 0.47 - weave), abs(r - 0.47 + weave));
		float fine = clamp(0.8 * gpx, 0.008, 0.02);
		float in_thread = (1.0 - smoothstep(fine - 0.5 * gpx, fine + 0.5 * gpx, thread)) * (1.0 - smoothstep(0.012, 0.03, gpx));
		if (kind == 6) {
			const float POINTS = 8.0;
			float step_ = 2.0 * PI / POINTS;
			float aside = abs(mod(turn, step_) - 0.5 * step_) * r;
			float tooth = aside - 0.36 * (r - 0.4);
			in_thread = (1.0 - smoothstep(-0.5 * gpx, 0.5 * gpx, tooth)) * step(0.4, r) * step(r, SELECTION_RING);
		}
		float light = pow(0.5 + 0.5 * cos(turn - 0.7 * TIME), 3.0);
		vec3 gold = mix(vec3(1.0, 0.7, 0.26), vec3(1.0, 0.95, 0.78), light);
		if (kind == 6) {
			gold = mix(vec3(0.72, 0.07, 0.035), vec3(1.0, 0.3, 0.14), light);
		}
		float shade = 0.22 * (1.0 - smoothstep(0.3, SELECTION_RING, r));
		float soft = glow * mix(0.4, 0.75, light);
		ALBEDO = mix(mix(RIM_COLOR, gold, clamp(soft * 3.0, 0.0, 1.0)), gold, max(in_ring, in_thread));
		ALPHA = max(max(0.98 * in_ring, mix(0.45, 0.85, light) * in_thread), max(soft, shade)) * ring_shown;
	} else {
		ALBEDO = vec3(1.0, 0.97, 0.86);
		ALPHA = 0.05 + 0.10 * (1.0 - smoothstep(0.0, 0.45, d));
	}
}
