# Draws the mist of world_mist.gd after the scene, at half resolution. Uses Godot's own
# compositor on the match camera; without a rendering device (headless) it does nothing.
#
# First step: for every drawn point a ray is marched through a box around the map, up to
# whatever solid thing stands there, so the mist stands in the world and not on the
# screen. Nothing is kept between frames: no trails.
# Second step: remembered land is dimmed, and the mist is laid over the picture. Each
# pixel takes it from the points nearby that stand at its own depth, so that edges stay
# sharp.
extends CompositorEffect

const COMMON := "#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0, std140) uniform Values {
	mat4 camera;
	vec4 lens;  // from the projection: 1 / x, 1 / y, and its two depth numbers
	vec2 map_from;
	vec2 map_size;
	vec4 box_from_;
	vec4 box_to_;
	vec4 to_sun_;
	vec4 shade_;
	vec4 light_;
	ivec2 full_size;
	int scale;
	float clock;
	float change;  // 0..1, from before to after
	float thickness;
	float ravine_thickness;
	float strength;
};
layout(set = 0, binding = 1) uniform sampler2D depth_texture;

float raw_depth(ivec2 at) {
	return texelFetch(depth_texture, clamp(at, ivec2(0), full_size - 1), 0).r;
}

// Distance in front of the camera. The depth is 1 near and 0 far.
float in_front(float raw) {
	return lens.w / (raw + lens.z);
}

// The full pixel whose depth stands for a drawn point.
ivec2 pixel_of(ivec2 point) {
	return point * scale + ivec2(scale / 2);
}
"

const MARCH := "
// R: an even surface over the ground that also spans hollows, G: the ground itself,
// smoothed, B: distance outside the map's hull, A: share of the mist that always lies
// in the ravine and thinly behind it.
layout(set = 0, binding = 2) uniform sampler2D ground_map;
// R: the lower surface of the ravine's own mist, G: distance to the map's edge, negative
// outside it,
// B: the highest mist surface within LONG_STEP, so that no step jumps over a plateau.
layout(set = 0, binding = 3) uniform sampler2D ravine_map;
// Distance outside the land the player has seen, R: before the last change, G: after.
// B and A: the same for how dimmed it is.
layout(set = 0, binding = 4) uniform sampler2D seen_map;
layout(set = 0, binding = 5) uniform sampler3D noise_map;
layout(set = 0, binding = 6, rgba16f) uniform restrict writeonly image2D mist;

#define box_from box_from_.xyz
#define box_to box_to_.xyz
#define to_sun to_sun_.xyz
#define shade_color shade_.rgb
#define light_color light_.rgb

const int MOST_STEPS = 110;
const float LONG_STEP = 2.0;
const float SHORT_STEP = 0.4;  // thinner than any mist
// The billowing mist closes over the far half of the tile beside the seen ones.
const float EDGE_FROM = 0.75;
const float EDGE_TO = 1.8;
const float WANDER = 0.7;
// From that tile's nearest edge to its far one a veil without holes thickens gradually:
// things there are glimpsed.
const float VEIL_FROM = -0.1;
const float VEIL_TO = 1.6;
const float VEIL_HEIGHT = 1.25;
const float VEIL_DENSITY = 0.42;

// Large veils and finer streaks, drifting different ways and slowly rolling over.
vec3 along_drift(vec3 p) {
	return vec3(p.x * 0.8 + p.z * 0.6, p.y * 1.5, p.z * 0.8 - p.x * 0.6);
}

float stretched(float n) {
	return clamp((n - 0.5) * 1.7 + 0.5, 0.0, 1.0);
}

float large_veils(vec3 a) {
	return stretched(textureLod(noise_map, a * 0.062 + clock * vec3(0.0042, -0.0030, 0.0018), 0.0).r);
}

float streaks(vec3 p, vec3 a, float large) {
	// Drawn out along the drift, and bent by the large veils.
	vec3 b = vec3(a.x * 0.13, p.y * 0.34, a.z * 0.31) + (large - 0.5) * vec3(0.3, 0.12, 0.53);
	return stretched(textureLod(noise_map, b + clock * vec3(0.0085, -0.0055, 0.0030), 0.0).r);
}

// `skip` is how far the ray can go on without missing mist, when there is none here.
float density_at(vec3 p, float steep, out float skip, out float lit) {
	lit = 0.0;
	vec2 uv = (p.xz - map_from) / map_size;
	vec4 ground = textureLod(ground_map, uv, 0.0);
	vec3 ravine = textureLod(ravine_map, uv, 0.0).rgb;
	if (p.y > ground.r + thickness * 1.3) {
		skip = p.y > ravine.b + thickness * 1.3 ? LONG_STEP : SHORT_STEP;
		return 0.0;
	}
	skip = 0.0;
	vec2 seen = textureLod(seen_map, uv, 0.0).rg;
	float unseen = mix(seen.r, seen.g, change);
	// Well inside known land.
	if (min(VEIL_FROM - unseen, ravine.g - 0.4) > 0.0) {
		skip = SHORT_STEP;
		return 0.0;
	}
	vec3 a = along_drift(p);
	float large = large_veils(a);
	float wander = (large - 0.5) * WANDER;
	float near_map = 1.0 - smoothstep(1.2, 6.5, ground.b + wander);
	float hiding = smoothstep(EDGE_FROM, EDGE_TO, unseen + wander) * near_map;
	// Flat views pass through more of it: thinner there, so that it hides as much.
	float veil = pow(clamp((unseen - VEIL_FROM) / (VEIL_TO - VEIL_FROM), 0.0, 1.0), 0.85) * near_map * VEIL_DENSITY * (0.8 + 0.4 * large)
		* smoothstep(0.0, 0.5, ground.r + VEIL_HEIGHT - p.y) * clamp(steep * 1.5, 0.3, 1.0);
	lit = 0.25 + 0.5 * large;
	float cover = max(hiding, ground.a);
	if (cover <= 0.001) {
		return veil;
	}
	// Where it gives way it sinks as well as thins.
	float top = mix(ravine_thickness * (0.45 + 1.1 * large), thickness * (0.7 + 0.6 * large), hiding) * mix(0.25, 1.0, cover);
	float depth = top + mix(ravine.r, ground.r, hiding) - p.y;
	if (depth <= 0.0) {
		return veil;
	}
	float fine = streaks(p, a, large);
	float body = smoothstep(0.0, 0.75, depth);
	float hollow = smoothstep(0.05, 0.9, ground.r - ground.g);
	float torn = smoothstep(0.12, 0.74, 0.42 * large + 0.58 * fine + 0.14 * body + 0.14 * hollow - 0.45 * (1.0 - cover));
	// Over unseen land the veils are its relief, not holes in it.
	torn = mix(torn, 1.0, 0.62 * hiding * hiding);
	// Pale on top, darker inside and on the side away from the sun.
	float rise = large - large_veils(along_drift(vec3(p.x + to_sun.x * 0.9, p.y, p.z + to_sun.z * 0.9)));
	float cloud = body * torn * cover * mix(0.85, 1.35, hollow);
	float cloud_lit = clamp(0.16 + 0.62 * exp(-1.5 * depth) + 0.9 * rise + 0.6 * (fine - 0.45), 0.0, 1.0);
	lit = mix(lit, cloud_lit, cloud / max(cloud + veil, 0.0001));
	return max(cloud, veil);
}

void main() {
	ivec2 point = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(point, imageSize(mist)))) {
		return;
	}
	ivec2 pixel = pixel_of(point);
	vec2 screen = (vec2(pixel) + 0.5) / vec2(full_size) * 2.0 - 1.0;
	vec3 view = vec3(screen * lens.xy, -1.0);
	float solid = in_front(raw_depth(pixel)) * length(view);
	vec3 eye = camera[3].xyz;
	vec3 dir = normalize(mat3(camera) * view);
	vec3 a = (box_from - eye) / dir;
	vec3 b = (box_to - eye) / dir;
	vec3 near = min(a, b);
	vec3 far = max(a, b);
	float t = max(max(near.x, max(near.y, near.z)), 0.0);
	float end = min(min(far.x, min(far.y, far.z)), solid);
	float jitter = fract(52.9829189 * fract(dot(vec2(point) + 0.5, vec2(0.06711056, 0.00583715))));
	float clear = 1.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < MOST_STEPS && t < end; i++) {
		// Each sample sits at the pixel's own place within its step, or the steps show
		// as stripes.
		float stride = 0.08 + 0.021 * t;
		vec3 p = eye + dir * (t + jitter * stride);
		float skip;
		float lit;
		float d = density_at(p, abs(dir.y), skip, lit);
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
	// The colour is already weighted by how much it covers.
	imageStore(mist, point, vec4(sum, 1.0 - clear));
}
"

const LAY := "
layout(set = 0, binding = 2) uniform sampler2D mist;
layout(set = 0, binding = 3, rgba16f) uniform restrict image2D picture;
layout(set = 0, binding = 4) uniform sampler2D ravine_map;  // both as above
layout(set = 0, binding = 5) uniform sampler2D seen_map;

const float DIM = 0.34;
const float FADED = 0.4;  // towards grey

// How much the land at a pixel is out of sight, but seen before.
float dimmed(ivec2 pixel, float own) {
	vec2 screen = (vec2(pixel) + 0.5) / vec2(full_size) * 2.0 - 1.0;
	vec3 at = (camera * vec4(vec3(screen * lens.xy, -1.0) * own, 1.0)).xyz;
	vec2 uv = (at.xz - map_from) / map_size;
	vec4 seen = textureLod(seen_map, uv, 0.0);
	return mix(seen.b, seen.a, change) * smoothstep(-1.5, -0.2, textureLod(ravine_map, uv, 0.0).g)
		* (1.0 - smoothstep(0.0, 0.8, mix(seen.r, seen.g, change)));
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(pixel, full_size))) {
		return;
	}
	float own = in_front(raw_depth(pixel));
	vec2 place = (vec2(pixel) - float(scale / 2)) / float(scale);
	ivec2 middle = ivec2(round(place));
	ivec2 last = textureSize(mist, 0) - 1;
	vec4 sum = vec4(0.0);
	float weights = 0.0;
	// Three by three: as many as the jitter's pattern needs to even out.
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 point = clamp(middle + ivec2(x, y), ivec2(0), last);
			vec2 near = max(1.6 - abs(vec2(middle + ivec2(x, y)) - place), 0.0);
			float there = in_front(raw_depth(pixel_of(point)));
			float w = (near.x * near.y + 0.01) / (0.02 + abs(there - own) / own);
			sum += texelFetch(mist, point, 0) * w;
			weights += w;
		}
	}
	vec4 over = sum / weights;
	float dim = dimmed(pixel, own);
	if (over.a <= 0.001 && dim <= 0.001) {
		return;
	}
	vec4 under = imageLoad(picture, pixel);
	float grey = dot(under.rgb, vec3(0.2126, 0.7152, 0.0722));
	under.rgb = mix(under.rgb, vec3(grey), FADED * dim) * (1.0 - DIM * dim);
	imageStore(picture, pixel, vec4(under.rgb * (1.0 - over.a) + over.rgb, under.a));
}
"

const SHADE := Color(0.21, 0.235, 0.32)
const LIGHT := Color(0.49, 0.54, 0.625)
const THICKNESS := 1.4
const RAVINE_THICKNESS := 0.95
const STRENGTH := 2.5

const SCALE := 2  # a drawn point is this many pixels wide

# Set by world_mist.gd before the first frame.
var maps := {}  # name -> Texture
var map_from := Vector2.ZERO
var map_size := Vector2.ONE
var box_from := Vector3.ZERO
var box_to := Vector3.ONE
var to_sun := Vector3.UP
var clock := 0.0
var change := 1.0

var _device: RenderingDevice = null
var _march := RID()
var _march_pipeline := RID()
var _lay := RID()
var _lay_pipeline := RID()
var _values := RID()
var _clamped := RID()
var _repeated := RID()


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_prepare)


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or _device == null:
		return
	# The pipelines go with their shaders.
	for rid in [_march, _lay, _values, _clamped, _repeated]:
		if rid.is_valid():
			_device.free_rid(rid)


func _prepare() -> void:
	_device = RenderingServer.get_rendering_device()
	if _device == null:
		return
	_march = _compiled(COMMON + MARCH)
	_lay = _compiled(COMMON + LAY)
	if not _march.is_valid() or not _lay.is_valid():
		return
	_march_pipeline = _device.compute_pipeline_create(_march)
	_lay_pipeline = _device.compute_pipeline_create(_lay)
	_values = _device.uniform_buffer_create(_packed(Transform3D(), Vector4.ONE, Vector2i.ONE, 1).size())
	_clamped = _device.sampler_create(_sampler(RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE))
	_repeated = _device.sampler_create(_sampler(RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT))


func _compiled(code: String) -> RID:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = code
	var spirv := _device.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error("world_mist_effect: %s" % spirv.compile_error_compute)
		return RID()
	return _device.shader_create_from_spirv(spirv)


static func _sampler(repeat: RenderingDevice.SamplerRepeatMode) -> RDSamplerState:
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.repeat_u = repeat
	state.repeat_v = repeat
	state.repeat_w = repeat
	return state


# The values in the order of the shaders' block.
func _packed(camera: Transform3D, lens: Vector4, size: Vector2i, scale: int) -> PackedByteArray:
	var b := camera.basis
	var shade := SHADE.srgb_to_linear()
	var light := LIGHT.srgb_to_linear()
	var bytes := PackedFloat32Array([
		b.x.x, b.x.y, b.x.z, 0.0, b.y.x, b.y.y, b.y.z, 0.0, b.z.x, b.z.y, b.z.z, 0.0,
		camera.origin.x, camera.origin.y, camera.origin.z, 1.0,
		lens.x, lens.y, lens.z, lens.w, map_from.x, map_from.y, map_size.x, map_size.y,
		box_from.x, box_from.y, box_from.z, 0.0, box_to.x, box_to.y, box_to.z, 0.0,
		to_sun.x, to_sun.y, to_sun.z, 0.0, shade.r, shade.g, shade.b, 0.0, light.r, light.g, light.b, 0.0,
	]).to_byte_array()
	bytes.append_array(PackedInt32Array([size.x, size.y, scale]).to_byte_array())
	bytes.append_array(PackedFloat32Array([
		clock, change, THICKNESS, RAVINE_THICKNESS, STRENGTH,
	]).to_byte_array())
	return bytes


func _render_callback(_type: int, data: RenderData) -> void:
	if _device == null or not _lay_pipeline.is_valid() or not _march_pipeline.is_valid() or maps.is_empty():
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := data.get_render_scene_data()
	if buffers == null or scene == null:
		return
	var size := buffers.get_internal_size()
	if size.x < 2 or size.y < 2:
		return
	var drawn := Vector2i(ceili(float(size.x) / SCALE), ceili(float(size.y) / SCALE))
	var projection := scene.get_cam_projection()
	# It comes ready for the graphics card: y downwards, depth 1 near and 0 far.
	var lens := Vector4(1.0 / projection.x.x, 1.0 / projection.y.y, projection.z.z, projection.w.z)
	var values := _packed(scene.get_cam_transform(), lens, size, SCALE)
	_device.buffer_update(_values, 0, values.size(), values)
	if not buffers.has_texture(&"world_mist", &"drawn"):
		buffers.create_texture(
			&"world_mist", &"drawn", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, drawn, 1, 1, true, false
		)
	var mist := buffers.get_texture(&"world_mist", &"drawn")
	var depth := buffers.get_depth_texture()

	var march: Array[RDUniform] = [_buffer(0), _texture(1, depth, _clamped)]
	for pair in [[2, "ground_map"], [3, "ravine_map"], [4, "seen_map"]]:
		march.append(_texture(pair[0], RenderingServer.texture_get_rd_texture(maps[pair[1]].get_rid()), _clamped))
	march.append(_texture(5, RenderingServer.texture_get_rd_texture(maps["noise_map"].get_rid()), _repeated))
	march.append(_image(6, mist))
	var lay: Array[RDUniform] = [_buffer(0), _texture(1, depth, _clamped), _texture(2, mist, _clamped), _image(3, buffers.get_color_texture())]
	for pair in [[4, "ravine_map"], [5, "seen_map"]]:
		lay.append(_texture(pair[0], RenderingServer.texture_get_rd_texture(maps[pair[1]].get_rid()), _clamped))
	for step in [[_march, _march_pipeline, march, drawn], [_lay, _lay_pipeline, lay, size]]:
		var list := _device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(list, step[1])
		_device.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(step[0], 0, step[2]), 0)
		_device.compute_list_dispatch(list, ceili(step[3].x / 8.0), ceili(step[3].y / 8.0), 1)
		_device.compute_list_end()


func _buffer(binding: int) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, binding, [_values])


static func _texture(binding: int, texture: RID, sampler: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, binding, [sampler, texture])


static func _image(binding: int, texture: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, binding, [texture])


static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = type
	uniform.binding = binding
	for id in ids:
		uniform.add_id(id)
	return uniform
