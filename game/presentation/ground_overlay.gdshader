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
// 3 = the map's outer edge (PROTOTYPE).
uniform int kind = 0;

void vertex() {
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
		float line = max(0.022, 1.1 * px);
		ALBEDO = vec3(0.93, 0.88, 0.72);
		ALPHA = 0.42 * (1.0 - smoothstep(line - 0.5 * px, line + 0.5 * px, d));
	} else {
		ALBEDO = vec3(1.0, 0.97, 0.86);
		ALPHA = 0.05 + 0.10 * (1.0 - smoothstep(0.0, 0.45, d));
	}
}
