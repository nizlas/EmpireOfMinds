# Basic Warrior v1 MVP visual (basic-warrior-visual-v1): the one setup of the
# rigged Basic Warrior v1 figures, shared by the Basic Warrior demo and the game's
# WorldUnitsView (dev override, see ENV_FLAG). Presentation only: no stats, no
# gameplay state, no provider access.
#
# What it reuses (one implementation each):
#   * the rigs' humanoid retarget imports (bw_prepare.gd --write-rig-import) and the
#     package clip library extracted from the A1 retargeted Meshy source, whose
#     clip names equal the generated_warrior GLB names (identity remap);
#   * the existing skinned-sole sampler (uthana_a1_native_import.gd) for the
#     model's sole plane;
#   * WorldUnitLegGrounder with the measured rest sole height and the opt-in
#     procedural stance steps;
#   * MvpClubGrip (presentation/world/basic_warrior_mvp_club_grip.gd), a LABELLED MVP grip,
#     never a certificate: the strict hand-fixture ingest refused all four rigs and
#     that refusal stays recorded per slot in the package manifest.
#
# The model node is normalised to the game warrior's rest hip height and turned to
# the game's effective forward (-Z under ModelRoot), so the caller keeps its own
# ModelRoot scale and yaw.
extends RefCounted

const Native = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a1/uthana_a1_native_import.gd")
const Grounder = preload("res://presentation/world/world_unit_leg_grounder.gd")
const MvpGrip = preload("res://presentation/world/basic_warrior_mvp_club_grip.gd")
const WeaponNormalize = preload("res://presentation/world/one_handed_weapon_normalize.gd")
const WeaponProfile = preload("res://presentation/world/one_handed_weapon_equipment_profile.gd")

const VERSION := "basic-warrior-visual-v1"
## Dev override for WorldUnitsView (off by default). "1" cycles the package's
## rigged figures by unit id (v2: unit id % 5 -> A, B, C, D, E); a string of slot
## letters (e.g. "E" or "BE") cycles only those. A-E are alternative generation
## outcomes for testing the pipeline, never a per-unit figure catalogue.
const ENV_FLAG := "EOM_BASIC_WARRIOR_MODELS"
## Package for the override: v2 (Smart Topology, owner-accepted demo) by default,
## "v1" for the earlier high-poly package, or the res:// path of any package's
## manifest (tools/basic_warrior/warrior.py writes one with a single warrior that
## every warrior unit then uses). A named package that is missing is an error and
## the units keep their ordinary models; it never falls back to another package.
const ENV_PACKAGE := "EOM_BASIC_WARRIOR_PACKAGE"
## "1" writes the slot letter and unit id above each figure in the match (off by
## default, also in one-PC debug). The five-figure demo has its own labels.
const ENV_LABELS := "EOM_BASIC_WARRIOR_LABELS"
const MANIFEST_PATH := "res://artifacts/basic_warrior_v2/demo_manifest.json"
const MANIFEST_PATH_V1 := "res://artifacts/basic_warrior_v1/demo_manifest.json"
const LIBRARY_PATH := "res://artifacts/basic_warrior_v1/animation/bw_shared_swing_library.res"
const GAME_GLB := "res://assets/prototype/3d/units/generated_warrior/generated_warrior_3d.glb"
const CLUB_GLB := "res://assets/prototype/3d/equipment/wooden_club/wooden_club.glb"
## The humanoid one-handed melee unit types (server role basic_melee) the dev
## override may render with these figures. Every other type keeps its own model.
const MELEE_HUMANOID_TYPES: Array[String] = ["warrior", "generated_warrior"]
## Unit types that always use this path with their own model, without the dev
## override: the existing Bronze-Armed Warrior model, imported with the same
## humanoid retarget as the shared clips' source. Its hands have no finger bones,
## so it holds the club with the fingerless variant of the MVP grip.
const RIG_BY_TYPE: Dictionary = {
	"bronze_armed_warrior": "res://assets/prototype/3d/units/bronze_armed_warrior/bronze_armed_warrior_3d.glb",
}
## The library's clip names are the generated_warrior GLB names, so the game's
## remap for this type is the identity table.
const CLIP_REMAP_TYPE := "generated_warrior"
const IDLE_CLIP := "Idle_3"
const LOOPING_CLIPS: Array[String] = ["Idle_3", "Walking", "Running"]
const PLAYER_NAME := "BasicWarriorAnimationPlayer"
const SOCKET_NAME := "MvpClubSocket"
const GRIP_NAME := "MvpClubGrip"
## Walk tempo for these figures (owner, 2026-10-25): the visual glide between
## tiles runs at this factor of the game's translation speed, and the Walking
## cadence is matched to that slower glide (walk_speed_scale). Presentation only:
## movement points, range, route, final position and server rules are unchanged.
const WALK_TEMPO_FACTOR := 0.8
## Figure height per rest hip height (layout and club length; the demo's ratio).
const HEIGHT_OF_HIP := 1.9

static var _library: AnimationLibrary = null
static var _ref_hip_model := -1.0
static var _slots: Array = []
static var _sole_y_by_rig := {}  # rig path -> model y offset under ModelRoot


## Rig path per slot letter for the env value (empty when the override is off or
## names no rigged slot).
static func env_rig_paths() -> Array[String]:
	var raw := OS.get_environment(ENV_FLAG).strip_edges().to_upper()
	var out: Array[String] = []
	if raw.is_empty() or raw == "0":
		return out
	for s in slots():
		if raw == "1" or raw.contains(str(s["letter"])):
			out.append(str(s["rig"]))
	return out


## Slot letter (A-E) of a package rig, or "".
static func letter_for_rig(rig_path: String) -> String:
	for s in slots():
		if str(s["rig"]) == rig_path:
			return str(s["letter"])
	return ""


## The type's own rig on this path, or "" (see RIG_BY_TYPE).
static func own_rig_for_type(type_id: String) -> String:
	return str(RIG_BY_TYPE.get(type_id, ""))


static func applies_to_type(type_id: String) -> bool:
	return MELEE_HUMANOID_TYPES.has(type_id)


static func manifest_path() -> String:
	var package := OS.get_environment(ENV_PACKAGE).strip_edges()
	match package.to_lower():
		"", "v2":
			return MANIFEST_PATH
		"v1":
			return MANIFEST_PATH_V1
	return package


## The package's rigged slots: [{letter, unit_id, rig, grip_blocker}], manifest order.
static func slots() -> Array:
	if not _slots.is_empty():
		return _slots
	var path := manifest_path()
	if not FileAccess.file_exists(path):
		push_error("Basic Warrior package manifest missing: %s" % path)
		return _slots
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _slots
	for e in (parsed as Dictionary).get("slots", []):
		var rig := str(e.get("rig", ""))
		if e.has("failed_reason") or rig.is_empty() or not ResourceLoader.exists(rig):
			continue
		_slots.append({
			"letter": str(e.get("label", "?")).substr(0, 1),
			"unit_id": str(e.get("unit_id", "")),
			"rig": rig,
			"grip_blocker": str(e.get("grip_blocker", "")),
		})
	return _slots


static func library() -> AnimationLibrary:
	if _library == null and ResourceLoader.exists(LIBRARY_PATH):
		_library = load(LIBRARY_PATH) as AnimationLibrary
		if _library != null:
			for clip in LOOPING_CLIPS:
				if _library.has_animation(clip):
					_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			_drop_hips_position_tracks(_library)
	return _library


## Hips track filter (one rule for every rig and package): ONLY the Hips
## POSITION track is removed, from all six clips (Idle_3, Walking, Running,
## Left_Slash, Hit_Reaction_1, Dead). Hips ROTATION (and every other bone's
## rotation) stays, so lean, twist and the fall's body orientation are animated.
## Why: the retarget import scales that track by a motion_scale derived from the
## provider rig's origin: 0 for rigs rooted at the hips (every v1 rig, v2 A/B/E),
## where the track never had any effect, and 1 for rigs rooted at the feet (v2
## C/D), where it floated the animated pelvis a hip height above the rest pose
## the leg grounder measures from and sank the figure to its knees. Dropping it
## gives every rig the accepted v1 behaviour. Godot clamps a runtime motion_scale
## of 0 to 1, so the track is dropped instead. What it costs (measured in the
## library, hip heights): Walking/Idle bob ~0.03-0.07, Left_Slash lunge ~0.1 down
## and ~0.19 forward, Dead fall 0.82 down; ModelRoot placement, the grounder and
## the view's corpse terrain support own those.
static func _drop_hips_position_tracks(lib: AnimationLibrary) -> void:
	for clip in lib.get_animation_list():
		var anim := lib.get_animation(clip)
		for t in range(anim.get_track_count() - 1, -1, -1):
			if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and str(anim.track_get_path(t)).ends_with(":Hips"):
				anim.remove_track(t)


## The game warrior's rest hip height in its own model space (scale 1).
static func reference_hip_model() -> float:
	if _ref_hip_model < 0.0:
		var model := (load(GAME_GLB) as PackedScene).instantiate() as Node3D
		_ref_hip_model = hip_height_model(model, Native.find_skeleton(model))
		model.free()
	return _ref_hip_model


## Rest hip height above the lower ankle in the model node's own space.
static func hip_height_model(model: Node3D, sk: Skeleton3D) -> float:
	if sk == null:
		return 0.0
	var hips := sk.find_bone("Hips")
	var lf := sk.find_bone("LeftFoot")
	var rf := sk.find_bone("RightFoot")
	if hips < 0 or lf < 0 or rf < 0:
		return 0.0
	var to_model := _skeleton_in_model(model, sk)
	var y := func(b: int) -> float: return (to_model * sk.get_bone_global_rest(b)).origin.y
	return float(y.call(hips)) - minf(float(y.call(lf)), float(y.call(rf)))


static func _skeleton_in_model(model: Node3D, sk: Skeleton3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = sk
	while n != null and n != model:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Instantiates one rig as an unparented model node: the clip library on its own
## AnimationPlayer, scale normalised to the game warrior's hip height, facing -Z.
## Returns {ok, model, skeleton, player} or {ok: false, reason}.
static func instantiate(rig_path: String) -> Dictionary:
	var lib := library()
	if lib == null:
		return {"ok": false, "reason": "clip library missing: %s" % LIBRARY_PATH}
	var packed := load(rig_path) as PackedScene
	if packed == null:
		return {"ok": false, "reason": "rig missing: %s" % rig_path}
	var model := packed.instantiate() as Node3D
	var sk: Skeleton3D = Native.find_skeleton(model)
	var hh := hip_height_model(model, sk)
	if sk == null or hh <= 1e-6:
		model.free()
		return {"ok": false, "reason": "rig has no humanoid skeleton: %s" % rig_path}
	var fwd: Vector3 = _skeleton_in_model(model, sk).basis * _forward_xz(sk)
	fwd.y = 0.0
	model.scale = Vector3.ONE * (reference_hip_model() / hh)
	if fwd.length_squared() > 1e-8:
		model.rotation.y = PI - atan2(fwd.x, fwd.z)
	# A model with clips of its own (Bronze-Armed Warrior) plays only the shared ones.
	for own in model.find_children("*", "AnimationPlayer", true, false):
		own.free()
	var player := AnimationPlayer.new()
	player.name = PLAYER_NAME
	model.add_child(player)
	player.add_animation_library("", lib)
	return {"ok": true, "model": model, "skeleton": sk, "player": player}


## The rest pose's forward. The toe-based measure fails when the hips rest further
## forward than the toes (Bronze-Armed Warrior); then the hip axis decides.
static func _forward_xz(sk: Skeleton3D) -> Vector3:
	var by_toes: Vector3 = Native.measure_forward_xz(sk)
	var left := sk.find_bone("LeftUpperLeg")
	var right := sk.find_bone("RightUpperLeg")
	if left < 0 or right < 0:
		return by_toes
	var lateral := sk.get_bone_global_rest(left).origin - sk.get_bone_global_rest(right).origin
	var by_hips := lateral.cross(Vector3.UP).normalized()
	return by_toes if by_toes.dot(by_hips) > 0.9 else by_hips


## In the tree, below `model_root`: stands the idle start pose's skinned soles on
## ModelRoot's origin plane (cached per rig) and returns the sole plane height in
## skeleton space for WorldUnitLegGrounder.set_rest_sole_height(). Afterwards the
## player is back on the clip it had (from its start), or on Idle_3.
static func ground_model(model: Node3D, sk: Skeleton3D, player: AnimationPlayer, model_root: Node3D, rig_path: String) -> float:
	var had := str(player.assigned_animation)
	if _sole_y_by_rig.has(rig_path):
		model.position.y = float(_sole_y_by_rig[rig_path])
	else:
		var c: Dictionary = Native.sample_sole_ground_contact(model, sk, player, IDLE_CLIP, 1)
		if bool(c.get("ok", false)):
			var o := model_root.global_position
			model.position.y -= model_root.to_local(Vector3(o.x, float(c["lowest_sole_y"]), o.z)).y
		_sole_y_by_rig[rig_path] = model.position.y
	player.play(had if not had.is_empty() else IDLE_CLIP)
	player.seek(0.0, true)
	sk.force_update_all_bone_transforms()
	return (sk.global_transform.affine_inverse() * model_root.global_position).y


static var _walk_scale_by_rig := {}

## Walking playback speed that makes the planted foot travel back as fast as the
## view translates the unit (stride matched to the fixed gameplay glide speed).
## Measured once per rig from the clip in the current world scale: the median
## horizontal speed of the lower foot over one cycle at playback 1.0. In the tree;
## leaves the player on the clip it had.
static func walk_speed_scale(sk: Skeleton3D, player: AnimationPlayer, rig_path: String, translation_speed: float) -> float:
	if _walk_scale_by_rig.has(rig_path):
		return float(_walk_scale_by_rig[rig_path])
	var had := str(player.assigned_animation)
	var anim := player.get_animation("Walking")
	var scale := 1.0
	if anim != null:
		player.play("Walking")
		var steps := 120
		var dt := anim.length / steps
		var lf := sk.find_bone("LeftFoot")
		var rf := sk.find_bone("RightFoot")
		var speeds: Array[float] = []
		var prev_side := -1
		var prev := Vector3.ZERO
		for i in steps + 1:
			player.seek(i * dt, true)
			sk.force_update_all_bone_transforms()
			var l := sk.to_global(sk.get_bone_global_pose(lf).origin)
			var r := sk.to_global(sk.get_bone_global_pose(rf).origin)
			var side := 0 if l.y < r.y else 1
			var low := l if side == 0 else r
			if side == prev_side:
				speeds.append(Vector2(low.x - prev.x, low.z - prev.z).length() / dt)
			prev_side = side
			prev = low
		speeds.sort()
		var stance := speeds[speeds.size() / 2] if not speeds.is_empty() else 0.0
		if stance > 1e-4:
			scale = clampf(translation_speed / stance, 0.5, 2.5)
	player.play(had if not had.is_empty() else IDLE_CLIP)
	player.seek(0.0, true)
	sk.force_update_all_bone_transforms()
	_walk_scale_by_rig[rig_path] = scale
	return scale


## The grounder settings these figures use (before setup()): measured rest sole
## height, stance steps, and blends/steps advanced by engine frames only.
static func configure_grounder(grounder, rest_sole_height_skel: float) -> void:
	grounder.set_rest_sole_height(rest_sole_height_skel)
	grounder.stance_steps_enabled = true
	grounder.hold_state_on_direct_pass = true


## Builds the club socket under `holder` and binds the MVP grip on `sk`'s right
## hand. Returns the grip report (mvp: true, certified: false). Call
## place_grip_last() after every other modifier has been added.
static func attach_mvp_club(sk: Skeleton3D, holder: Node3D, figure_height_world: float) -> Dictionary:
	var socket := Node3D.new()
	socket.name = SOCKET_NAME
	holder.add_child(socket)
	var club := (load(CLUB_GLB) as PackedScene).instantiate() as Node3D
	club.name = "WoodenClub"
	socket.add_child(club)
	var analysis: Dictionary = WeaponNormalize.analyze(club, figure_height_world * WeaponProfile.TARGET_LENGTH_RATIO)
	if not bool(analysis.get("ok", false)):
		socket.queue_free()
		return {"ok": false, "mvp": true, "certified": false, "reason": "club normalisation failed"}
	WeaponNormalize.apply_normalize(club, analysis)
	var length := float(analysis.get("target_length", 0.2))
	socket.set_meta("club_length", length)
	var grip = MvpGrip.new()
	grip.name = GRIP_NAME
	sk.add_child(grip)
	var radius := club_grip_radius(socket, length)
	var r: Dictionary = (
		grip.bind(sk, socket, radius) if grip.has_finger_bones(sk)
		else grip.bind_fingerless(sk, socket, radius)
	)
	if not bool(r.get("ok", false)):
		grip.queue_free()
		socket.queue_free()
	return r


## The MVP grip reads the final hand pose, so it must run after the grounder.
static func place_grip_last(sk: Skeleton3D) -> void:
	var grip := sk.get_node_or_null(GRIP_NAME)
	if grip != null:
		sk.move_child(grip, -1)


## Median distance of the club's vertices around the grip point from the shaft
## axis (+Y of the socket), within 10% of the club length.
static func club_grip_radius(socket: Node3D, length: float) -> float:
	var radii: Array[float] = []
	var to_socket := socket.global_transform.affine_inverse()
	for node in socket.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var xf: Transform3D = to_socket * mi.global_transform
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p: Vector3 = xf * v
				if absf(p.y) < 0.1 * length:
					radii.append(Vector2(p.x, p.z).length())
	if radii.is_empty():
		return 0.012 * length / 0.2
	radii.sort()
	return radii[radii.size() / 2]


## World position of the club head (socket +Y at the normalised length), or INF.
static func club_head_world(unit_root: Node3D) -> Vector3:
	var socket := unit_root.get_node_or_null(SOCKET_NAME) as Node3D
	if socket == null:
		return Vector3.INF
	return socket.global_transform * Vector3(0.0, float(socket.get_meta("club_length", 0.0)), 0.0)
