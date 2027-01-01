// PROTOTYPE rock for steep faces (presentation/world/world_rock_walls.gd).
//
// The map's stone textures with the cliff material's strengths and scale, but laid
// on from three world directions and blended by the smooth surface direction
// (COLOR, as 0..1). Irregular faces then have no texture seams between them and no
// stretching, which a texture direction per triangle gives.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D stone_albedo_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D stone_normal_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D stone_roughness_tex : repeat_enable, filter_linear_mipmap;
uniform float scale = 0.35;
uniform float albedo_multiplier = 0.55;
uniform float normal_strength = 0.55;
uniform float specular_level = 0.25;

varying vec3 at;
varying vec3 facing;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz * scale;
	facing = COLOR.rgb * 2.0 - 1.0;
}

vec3 bump(vec2 uv) {
	return mix(vec3(0.0, 0.0, 1.0), texture(stone_normal_tex, uv).xyz * 2.0 - 1.0, normal_strength);
}

void fragment() {
	vec3 w = pow(abs(normalize(facing)), vec3(5.0));
	w /= w.x + w.y + w.z;
	vec2 ux = vec2(at.z, at.y);
	vec2 uy = vec2(at.x, -at.z);
	vec2 uz = vec2(at.x, at.y);
	ALBEDO = albedo_multiplier * (texture(stone_albedo_tex, ux).rgb * w.x
		+ texture(stone_albedo_tex, uy).rgb * w.y + texture(stone_albedo_tex, uz).rgb * w.z);
	ROUGHNESS = texture(stone_roughness_tex, ux).r * w.x
		+ texture(stone_roughness_tex, uy).r * w.y + texture(stone_roughness_tex, uz).r * w.z;
	METALLIC = 0.0;
	SPECULAR = specular_level;
	// Each projection's bump tilts the surface direction along its own two axes.
	vec3 bx = bump(ux);
	vec3 by = bump(uy);
	vec3 bz = bump(uz);
	vec3 tilt = vec3(0.0, bx.y, bx.x) * w.x + vec3(by.x, 0.0, -by.y) * w.y + vec3(bz.x, bz.y, 0.0) * w.z;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + tilt), 0.0)).xyz);
}
