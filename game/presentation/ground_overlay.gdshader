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
// 3 = how far the selected unit can go, 4 = the way it would take.
uniform int kind = 0;
// Ground-plane tile centres from where the unit stands to where it would go.
uniform vec2 route[32];
uniform int route_points = 0;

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
		float d_dash = along > 0.3 && from_end > RING + 0.5 * DASH ? length(vec2(across, in_dash)) : 1e5;
		float d_line = min(d_dash, abs(from_end - RING));
		float in_line = 1.0 - smoothstep(line - 0.5 * gpx, line + 0.5 * gpx, d_line);
		float rim = 0.55 * (1.0 - smoothstep(line, line + 0.05, d_line));
		float inside = 0.14 * (1.0 - smoothstep(RING - gpx, RING, from_end));
		ALBEDO = mix(mix(RIM_COLOR, vec3(1.0, 0.62, 0.16), step(rim, inside)), vec3(1.0, 0.8, 0.42), in_line);
		ALPHA = mix(max(rim, inside), 0.97, in_line);
	} else {
		ALBEDO = vec3(1.0, 0.97, 0.86);
		ALPHA = 0.05 + 0.10 * (1.0 - smoothstep(0.0, 0.45, d));
	}
}
