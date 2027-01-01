# Orbit camera for the shared runtime terrain world (N3c.2; moved out of
# game/dev/ in N3c.6 so the runtime world does not depend on dev code).
# Same accepted N3c.2 behavior; production camera polish is a later slice.
# No gameplay integration.
#
# Orbit state is (target, yaw, pitch, distance) around a ground-plane target:
# - unrestricted 360° yaw (wrapped);
# - pitch clamped to [MIN_PITCH_DEG, MAX_PITCH_DEG]: the camera stays above
#   the target's ground plane, so very low near-side views never pass below
#   the terrain;
# - map-relative zoom limits derived from the generated mesh AABB;
# - ground-plane panning of the orbit target, clamped to the map bounds
#   (plus margin);
# - deterministic strategic and low-angle presets; reset returns to the
#   strategic view.
extends Camera3D

const MIN_PITCH_DEG := 2.0
const MAX_PITCH_DEG := 85.0
const MIN_ZOOM_FACTOR := 0.15
const MAX_ZOOM_FACTOR := 3.0
const PAN_BOUNDS_MARGIN_FACTOR := 0.25

# Strategic preset reproduces the accepted fixed N3c.1 framing:
# direction (0.62, 0.78, 0.70).normalized() at distance 1.1 x extent.
const STRATEGIC_YAW_DEG := 41.5
const STRATEGIC_PITCH_DEG := 51.3
const STRATEGIC_ZOOM_FACTOR := 1.1

const LOW_ANGLE_YAW_DEG := 41.5
const LOW_ANGLE_PITCH_DEG := 8.0
const LOW_ANGLE_ZOOM_FACTOR := 0.55

const ORBIT_SPEED_DEG_PER_PX := 0.35
const PAN_SPEED_PER_PX := 0.0015
const ZOOM_STEP_FACTOR := 1.12
const GLIDE_SECONDS := 0.45

# With a landscape the farthest zoom is where the whole map just fits the window, seen
# straight down from the direction that suits it best. Maps that need more than
# FULL_FIT get only this part of the rest, and small maps never less than LEAST_FIT.
# (owner, 2027-01-01; provisional for larger maps than today's)
const FULL_FIT := 12.5
const LARGER_MAP_PART := 0.25
const LEAST_FIT := 9.0
const FIT_YAW_STEP_DEG := 5
# How far the camera backs out past the map's edge, and the height above which the
# focus is held inside the edge, as parts of the farthest zoom.
const BACK_OUT := 0.42
const FREE_HEIGHT := 0.65

var target := Vector3.ZERO
var yaw_deg := STRATEGIC_YAW_DEG
var pitch_deg := STRATEGIC_PITCH_DEG
var distance := 1.0

var _map_center := Vector3.ZERO
var _map_extent := 1.0
var _min_distance := MIN_ZOOM_FACTOR
var _max_distance := MAX_ZOOM_FACTOR
var _pan_bounds := AABB()

# Temporary close-up (begin_close_up / end_close_up). The limit is a Callable
# returning the farthest allowed distance for the current view; it only stops
# zooming OUT and never moves the camera by itself.
var _zoom_out_limit := Callable()
# Limits from the landscape (world_surroundings.gd): {} or outline (the map's convex
# hull, Vector2 x/z), far, lowest_height (Callable camera position, target -> lowest
# allowed height).
var _landscape := {}
var _sides: Array = []  # [direction out, place along it] for each side of the outline
# The focus the player chose. `target` is held inside the limits of the view; turning
# or zooming back gives the chosen focus again.
var _chosen := Vector3.ZERO
var _held := Vector3.INF
var _overview_yaw := STRATEGIC_YAW_DEG  # the direction that suits the map best
var _aabb := AABB()
# {} when still, else from_target/to_target/from_distance/to_distance/time.
var _glide := {}


# Initial framing derived from the generated mesh AABB; ends in the
# strategic preset.
func configure_from_aabb(aabb: AABB) -> void:
	_aabb = aabb
	_map_center = aabb.get_center()
	_map_extent = maxf(maxf(aabb.size.x, aabb.size.z), 1e-3)
	_min_distance = MIN_ZOOM_FACTOR * _map_extent
	_max_distance = MAX_ZOOM_FACTOR * _map_extent
	var margin := PAN_BOUNDS_MARGIN_FACTOR * _map_extent
	_pan_bounds = aabb.grow(margin)
	far = 4.0 * _map_extent + 100.0
	preset_strategic()


# Zoom and pan that follow the map's own outline, and a camera lifted over the ground
# it would be in or behind. Ends in the strategic view.
func set_landscape_limits(limits: Dictionary) -> void:
	_landscape = limits
	_sides.clear()
	var outline: PackedVector2Array = limits["outline"]
	var middle := Vector2(_map_center.x, _map_center.z)
	for i in outline.size():
		var out := (outline[i] - outline[i - 1]).orthogonal().normalized()
		if out.dot(outline[i] - middle) < 0.0:
			out = -out
		_sides.append([out, out.dot(outline[i])])
	far = limits["far"]
	_fit_zoom()
	if is_inside_tree() and not get_viewport().size_changed.is_connected(_on_window_resized):
		get_viewport().size_changed.connect(_on_window_resized)
	preset_strategic()


func _fit_zoom() -> void:
	var size := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(5.0, 3.0)
	_max_distance = maxf(farthest_zoom(_landscape["outline"], size.x / maxf(size.y, 1.0)), _min_distance)


# The farthest zoom over a map with this outline in a window `aspect` times as wide as
# high. One distance for all directions and tilts, so that turning never zooms.
func farthest_zoom(outline: PackedVector2Array, aspect: float) -> float:
	var half := tan(deg_to_rad(fov) * 0.5)
	var fit := INF
	for yaw in range(0, 180, FIT_YAW_STEP_DEG):
		var right := Vector2(cos(deg_to_rad(yaw)), -sin(deg_to_rad(yaw)))
		var needed := 0.0
		for p in outline:
			var v := p - Vector2(_map_center.x, _map_center.z)
			needed = maxf(needed, maxf(absf(v.dot(right)) / aspect, absf(v.dot(right.orthogonal()))) / half)
		if needed < fit - 1e-3:
			fit = needed
			_overview_yaw = yaw
	return maxf(LEAST_FIT, fit if fit <= FULL_FIT else FULL_FIT + LARGER_MAP_PART * (fit - FULL_FIT))


# A view at the farthest zoom stays there; others move only if they are beyond it.
func _on_window_resized() -> void:
	var farthest := distance >= _max_distance - 1e-3
	_fit_zoom()
	if farthest and not _zoom_out_limit.is_valid():
		distance = _max_distance
	_apply_clamps()
	_apply_transform()


func preset_strategic() -> void:
	_glide = {}
	target = _map_center
	_held = Vector3.INF  # a new choice, also if it is where the view is held
	yaw_deg = STRATEGIC_YAW_DEG if _landscape.is_empty() else _overview_yaw
	pitch_deg = STRATEGIC_PITCH_DEG
	distance = _zoomed_out_to(STRATEGIC_ZOOM_FACTOR * _map_extent if _landscape.is_empty() else _max_distance, 0.0)
	_apply_clamps()
	_apply_transform()


func preset_low_angle() -> void:
	_glide = {}
	target = _map_center
	_held = Vector3.INF  # a new choice, also if it is where the view is held
	yaw_deg = LOW_ANGLE_YAW_DEG
	pitch_deg = LOW_ANGLE_PITCH_DEG
	distance = _zoomed_out_to(LOW_ANGLE_ZOOM_FACTOR * _map_extent, 0.0)
	_apply_clamps()
	_apply_transform()


func reset_view() -> void:
	preset_strategic()


func orbit(delta_yaw_deg: float, delta_pitch_deg: float) -> void:
	yaw_deg += delta_yaw_deg
	pitch_deg += delta_pitch_deg
	_apply_clamps()
	_apply_transform()


func zoom_by(factor: float) -> void:
	if not _glide.is_empty():
		_glide["to_distance"] = _zoomed_out_to(_glide["to_distance"] * factor, _glide["to_distance"])
		return
	distance = _zoomed_out_to(distance * factor, distance)
	_apply_clamps()
	_apply_transform()


# Ground-plane panning: the target keeps its height; movement follows the
# camera's flattened right/forward axes and is clamped to the map bounds.
func pan_screen(dx_px: float, dy_px: float) -> void:
	var yaw_rad := deg_to_rad(yaw_deg)
	var flat_forward := Vector3(-sin(yaw_rad), 0.0, -cos(yaw_rad))
	var flat_right := flat_forward.cross(Vector3.UP)
	var pan_scale := distance * PAN_SPEED_PER_PX
	var shift := (-flat_right * dx_px + flat_forward * dy_px) * pan_scale
	target += shift
	if not _glide.is_empty():
		_glide["from_target"] += shift
		_glide["to_target"] += shift
	_apply_clamps()
	_apply_transform()


# Glides so `point` is in the middle of the view, and closer if the camera is
# beyond the limit. Direction and tilt are kept.
func begin_close_up(point: Vector3, zoom_out_limit: Callable) -> void:
	_zoom_out_limit = zoom_out_limit
	var goal := clampf(minf(distance, zoom_out_limit.call()), _min_distance, _max_distance)
	# The target lies on the map's middle plane: follow the view direction from
	# the point down (or up) to it, bounded for very low views.
	var direction := transform.basis.z
	var along := clampf((point.y - _map_center.y) / direction.y, -0.25 * goal, 0.25 * goal)
	var centered := point - direction * along
	centered.y = _map_center.y
	_glide = {
		"from_target": target, "to_target": centered,
		"from_distance": distance, "to_distance": goal, "time": 0.0,
	}


# Lifts the limit and stops where the camera is.
func end_close_up() -> void:
	_zoom_out_limit = Callable()
	_glide = {}


func _process(delta: float) -> void:
	if _glide.is_empty():
		return
	_glide["time"] += delta
	var t := smoothstep(0.0, GLIDE_SECONDS, _glide["time"])
	target = _glide["from_target"].lerp(_glide["to_target"], t)
	distance = lerpf(_glide["from_distance"], _glide["to_distance"], t)
	if t >= 1.0:
		_glide = {}
	_apply_clamps()
	_apply_transform()


# `wanted`, held at the temporary limit but never pulled closer than `current`.
func _zoomed_out_to(wanted: float, current: float) -> float:
	if not _zoom_out_limit.is_valid():
		return wanted
	return clampf(minf(wanted, maxf(current, _zoom_out_limit.call())), _min_distance, _max_distance)


func camera_state() -> Dictionary:
	return {
		"yaw_deg": yaw_deg,
		"pitch_deg": pitch_deg,
		"distance": distance,
		"target": target,
		"position": position,
	}


func _apply_clamps() -> void:
	yaw_deg = fposmod(yaw_deg, 360.0)
	pitch_deg = clampf(pitch_deg, MIN_PITCH_DEG, MAX_PITCH_DEG)
	distance = clampf(distance, _min_distance, _max_distance)
	if not _landscape.is_empty():
		if target != _held:
			_chosen = target
		target = _focus_within_limits(_chosen)
	elif _pan_bounds.size != Vector3.ZERO:
		target.x = clampf(target.x, _pan_bounds.position.x, _pan_bounds.end.x)
		target.z = clampf(target.z, _pan_bounds.position.z, _pan_bounds.end.z)
	target.y = _map_center.y
	_held = target


# The focus nearest to `at` that is on the map, keeps the camera from backing out too
# far past the edge, and high up keeps the edge away from the middle of the view. The
# map's own centre is always allowed.
func _focus_within_limits(at: Vector3) -> Vector3:
	var back := Vector2(sin(deg_to_rad(yaw_deg)), cos(deg_to_rad(yaw_deg))) * cos(deg_to_rad(pitch_deg)) * distance
	var inset := maxf(0.0, distance * sin(deg_to_rad(pitch_deg)) - FREE_HEIGHT * _max_distance)
	var middle := Vector2(_map_center.x, _map_center.z)
	var focus := Vector2(at.x, at.z)
	var limits := PackedFloat32Array()
	var inside := true
	for side in _sides:
		var limit := maxf(minf(side[1] - inset, side[1] + BACK_OUT * _max_distance - back.dot(side[0])), middle.dot(side[0]))
		limits.append(limit)
		inside = inside and focus.dot(side[0]) <= limit
	if inside:
		return at
	# The nearest place on the border: on each side's line, the part the others allow.
	var nearest := middle
	var least := INF
	for i in _sides.size():
		var out: Vector2 = _sides[i][0]
		var along := out.orthogonal()
		var low := -INF
		var high := INF
		for k in _sides.size():
			var slope := along.dot(_sides[k][0])
			var room := limits[k] - limits[i] * out.dot(_sides[k][0])
			if absf(slope) < 1e-5:
				if room < -1e-4:
					high = -INF
			elif slope > 0.0:
				high = minf(high, room / slope)
			else:
				low = maxf(low, room / slope)
		if low > high + 1e-4:
			continue
		var place := out * limits[i] + along * clampf(focus.dot(along), low, maxf(low, high))
		if place.distance_squared_to(focus) < least:
			least = place.distance_squared_to(focus)
			nearest = place
	focus = nearest
	return Vector3(focus.x, at.y, focus.y)


func _apply_transform() -> void:
	var yaw_rad := deg_to_rad(yaw_deg)
	var pitch_rad := deg_to_rad(pitch_deg)
	var direction := Vector3(
		sin(yaw_rad) * cos(pitch_rad),
		sin(pitch_rad),
		cos(yaw_rad) * cos(pitch_rad)
	)
	position = target + direction * distance
	if not _landscape.is_empty():
		position.y = maxf(position.y, _landscape["lowest_height"].call(position, target))
	# Basis.looking_at instead of look_at: works outside the scene tree
	# (headless camera tests) and never depends on global transforms.
	transform.basis = Basis.looking_at((target - position).normalized(), Vector3.UP)


# --- desktop input (dev tool only) ---


var _orbiting := false
var _panning := false


# Lets go of a turn or pan that a press began.
func end_gesture() -> void:
	_orbiting = false
	_panning = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
				if button.button_index == MOUSE_BUTTON_LEFT and button.shift_pressed:
					_panning = button.pressed
					_orbiting = false
				else:
					_orbiting = button.pressed
					_panning = false
			MOUSE_BUTTON_MIDDLE:
				_panning = button.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					zoom_by(1.0 / ZOOM_STEP_FACTOR)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					zoom_by(ZOOM_STEP_FACTOR)
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _panning:
			pan_screen(motion.relative.x, motion.relative.y)
		elif _orbiting:
			orbit(
				-motion.relative.x * ORBIT_SPEED_DEG_PER_PX,
				motion.relative.y * ORBIT_SPEED_DEG_PER_PX
			)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		match key.keycode:
			KEY_R, KEY_HOME:
				reset_view()
			KEY_1:
				preset_strategic()
			KEY_2:
				preset_low_angle()
