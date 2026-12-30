# Basic Warrior MVP club grip (version basic-warrior-mvp-grip-v1).
#
# LABELLED MVP APPROXIMATION, NOT A CERTIFIED GRIP. It is used only for rigs whose
# strict hand-fixture ingest refused the certified A2 power grip, and it never
# reads or writes a fixture, certificate or calibration. The certified path
# (EquipmentAssembler + power_grip_1h_engine + certified fixture) is unchanged.
#
# Reused unchanged from the production grip chain:
#   * Mixamo52HandFamily.resolved_bone_map            (digit chains, both spellings)
#   * HumanoidHandProfile.derive_frame                 (longitudinal / volar / hinge axes)
#   * PowerGrip1hCalibration.CANON_FLEX_DEG            (canonical power-grip finger flexion)
#   * the engine's flexion rule: rest rotation x rotation about bone-local X, sign
#     from (hinge x longitudinal) . volar
#   * OneHandedWeaponNormalize                         (club length, grip point at origin,
#                                                       +Y toward the head on the radial side)
# MVP approximations (one rule for every rig, values computed per rig):
#   * the canonical flexion is scaled by one factor per hand so the curled fingers'
#     joint arc fits the club's grip radius plus an estimated finger thickness;
#   * the shaft axis runs through the fingers' arc centres (circumcentres of each
#     curled MCP/PIP/DIP), head toward the index side;
#   * the thumb closes around the shaft onto the outside of the index/middle middle
#     phalanges by a bounded per-joint aim (max 70 deg per joint from rest).
# Everything is solved once in hand-local space; every frame the finger and thumb
# rotations are written AFTER the animation and the club follows the hand bone.
extends SkeletonModifier3D

const Family = preload("res://presentation/equipment/mixamo_52_hand_family.gd")
const HandProfile = preload("res://presentation/equipment/humanoid_hand_profile.gd")
const Calibration = preload("res://presentation/equipment/power_grip_1h_calibration.gd")
const Normalize = preload("res://presentation/world/one_handed_weapon_normalize.gd")

const VERSION := "basic-warrior-mvp-grip-v2"
const FINGERS: Array[String] = ["index", "middle", "ring", "pinky"]
const FLEX_SCALE_MIN := 0.6
const FLEX_SCALE_MAX := 1.35
const FINGER_THICKNESS_OF_PHALANX := 0.32
const THUMB_JOINT_MAX_DEG := 70.0
const THUMB_ITERS := 8
## Fingerless hands: where the shaft crosses, from the wrist (0) to the fingertips (1).
const FINGERLESS_STATION := 0.55

var _hand_i := -1
var _across := Vector3.RIGHT
var _local_rot := {}  # bone index -> Quaternion (local pose rotation)
var _club: Node3D = null
var _club_in_hand := Transform3D.IDENTITY  # club transform in hand-bone space (skeleton units)
var report := {}


## Bind on the skeleton at rest. `club` is the club's SOCKET node, whose child is the
## length-normalised club (grip point at the socket origin, +Y toward the head);
## `club_radius_world` its grip radius.
func bind(skel: Skeleton3D, club: Node3D, club_radius_world: float) -> Dictionary:
	_club = club
	var bones: Dictionary = Family.resolved_bone_map(skel, "right")
	var frame: Dictionary = HandProfile.derive_frame(skel, Family, bones, "right", true, HandProfile.SPACE_SKELETON)
	if not bool(frame.get("ok", false)):
		return _fail("hand frame: %s" % str(frame.get("error_class", "?")))
	_hand_i = int(frame["hand_bone_index"])
	var s_sk: float = skel.global_transform.basis.get_scale().x
	if s_sk < 1e-9:
		return _fail("degenerate skeleton scale")
	var r_club: float = club_radius_world / s_sk
	var longitudinal: Vector3 = frame["longitudinal"]
	var volar: Vector3 = frame["volar"]
	_across = (frame["across"] as Vector3).normalized()
	var hinges: Dictionary = frame["hinge"]
	var chains := {}
	var signs := {}
	for finger in FINGERS:
		var idx: Array[int] = []
		for n in (bones[finger] as Array):
			var i := skel.find_bone(str(n))
			if i < 0:
				return _fail("missing %s bone %s" % [finger, n])
			idx.append(i)
		chains[finger] = idx
	# The engine's closing-sign rule; a finger below its 0.2 clarity bound takes
	# the sign its hand's clear fingers agree on (MVP rule: one hand's fingers
	# curl the same way), if at least two are clear and they agree.
	var closings := {}
	var clear_signs: Array[float] = []
	for finger in FINGERS:
		var closing: float = ((hinges[finger] as Vector3).cross(longitudinal)).dot(volar)
		closings[finger] = closing
		if absf(closing) >= 0.2:
			clear_signs.append(signf(closing))
	var agreed := 0.0
	if clear_signs.size() >= 2 and clear_signs.min() == clear_signs.max():
		agreed = clear_signs[0]
	var borrowed: Array[String] = []
	for finger in FINGERS:
		var closing: float = closings[finger]
		if absf(closing) >= 0.2:
			signs[finger] = signf(closing)
		elif agreed != 0.0:
			signs[finger] = agreed
			borrowed.append(finger)
		else:
			signs[finger] = 1.0  # signs are diagnostic only since v2 (flexion uses the across axis)
	var thumb: Array[int] = []
	for n in (bones["thumb"] as Array):
		var i := skel.find_bone(str(n))
		if i < 0:
			return _fail("missing thumb bone %s" % n)
		thumb.append(i)
	var canon: Dictionary = Calibration.finger_flex()

	# 1. One flexion scale per hand so the curled arc fits the shaft.
	var best_k := 1.0
	var best_err := INF
	var k := FLEX_SCALE_MIN
	while k <= FLEX_SCALE_MAX + 1e-6:
		_set_fingers(skel, chains, signs, canon, k)
		var fit := _arc_fit(skel, chains)
		var err: float = absf(float(fit["clearance"]) - r_club)
		if fit["ok"] and err < best_err:
			best_err = err
			best_k = k
		k += 0.05
	_set_fingers(skel, chains, signs, canon, best_k)
	var fit := _arc_fit(skel, chains)
	if not bool(fit["ok"]):
		return _fail("finger arc degenerate")

	# 2. Shaft frame from the arc centres: head toward the index side.
	var centre: Vector3 = fit["centre"]
	var axis: Vector3 = ((fit["index_centre"] as Vector3) - (fit["pinky_centre"] as Vector3)).normalized()
	var front: Vector3 = (volar - axis * volar.dot(axis)).normalized()
	var x_axis: Vector3 = axis.cross(front).normalized()
	var club_skel := Transform3D(Basis(x_axis, axis, front).scaled(Vector3.ONE / s_sk), centre)

	# 3. Thumb closes onto the outside of the index/middle middle phalanges.
	var g := _fk(skel)
	var pip_i: Vector3 = g[chains["index"][1]].origin
	var pip_m: Vector3 = g[chains["middle"][1]].origin
	var mid_pip: Vector3 = (pip_i + pip_m) * 0.5
	var outward: Vector3 = mid_pip - centre
	outward -= axis * outward.dot(axis)
	var phal: float = pip_i.distance_to(g[chains["index"][2]].origin)
	var target: Vector3 = mid_pip + outward.normalized() * phal * FINGER_THICKNESS_OF_PHALANX
	_solve_thumb(skel, thumb, target)

	var hand_rest: Transform3D = skel.get_bone_global_rest(_hand_i)
	_club_in_hand = hand_rest.affine_inverse() * club_skel
	report = {
		"version": VERSION, "ok": true, "mvp": true, "certified": false,
		"flex_scale": best_k, "club_radius_skel": r_club, "sign_borrowed": borrowed,
		"arc_clearance": float(fit["clearance"]), "arc_fit_error": best_err,
		"thumb_target_error": _thumb_tip(skel, thumb, _fk(skel)).distance_to(target) / maxf(phal, 1e-9),
	}
	_reset_to_rest(skel)
	return report


static func has_finger_bones(skel: Skeleton3D) -> bool:
	for n in (Family.resolved_bone_map(skel, "right")["index"] as Array):
		if skel.find_bone(str(n)) < 0:
			return false
	return true


## Variant for a rig whose hand is ONE bone: the fingers cannot close, so the club
## is only placed. The shaft runs across the palm, head toward the thumb side, at the
## centre of the modelled (half-open) fingers' hollow. Needs the humanoid retarget
## rest: right arm straight out to the side, palm down, thumb forward.
func bind_fingerless(skel: Skeleton3D, club: Node3D, club_radius_world: float) -> Dictionary:
	_club = club
	_hand_i = skel.find_bone("RightHand")
	var left := skel.find_bone("LeftUpperLeg")
	var right := skel.find_bone("RightUpperLeg")
	var s_sk: float = skel.global_transform.basis.get_scale().x
	if _hand_i < 0 or left < 0 or right < 0 or s_sk < 1e-9:
		return _fail("no humanoid right hand")
	var hand_rest: Transform3D = skel.get_bone_global_rest(_hand_i)
	var lateral := skel.get_bone_global_rest(left).origin - skel.get_bone_global_rest(right).origin
	var to_hand := hand_rest.basis.orthonormalized().inverse()
	var along := (to_hand * (hand_rest.origin - skel.get_bone_global_rest(skel.get_bone_parent(_hand_i)).origin)).normalized()
	var radial := to_hand * lateral.cross(Vector3.UP).normalized()
	radial = (radial - along * radial.dot(along)).normalized()
	var volar := (to_hand * Vector3.DOWN).slide(along).slide(radial).normalized()
	var points := _hand_points(skel, _hand_i)
	if points.is_empty():
		return _fail("no vertices follow the right hand")
	var reach := 0.0
	for p in points:
		reach = maxf(reach, p.dot(along))
	# Palm surface height and thumb-to-little-finger middle at the knuckles.
	var station := reach * FINGERLESS_STATION
	var heights: Array[float] = []
	var across: Array[float] = []
	for p in points:
		if absf(p.dot(along) - station) < reach * 0.12:
			heights.append(p.dot(volar))
			across.append(p.dot(radial))
	if heights.is_empty():
		return _fail("no vertices at the knuckles")
	heights.sort()
	across.sort()
	var palm: float = heights[int(heights.size() * 0.5)]
	var r_club: float = club_radius_world / s_sk
	var centre := along * station + radial * across[across.size() / 2] + volar * (palm + r_club)
	_club_in_hand = Transform3D(
		Basis(radial.cross(volar), radial, volar).scaled(Vector3.ONE / s_sk), centre
	)
	report = {
		"version": VERSION, "ok": true, "mvp": true, "certified": false, "fingerless": true,
		"club_radius_skel": r_club, "hand_reach_skel": reach,
	}
	return report


## Vertices that mainly follow `bone`, in that bone's space (skeleton units).
static func _hand_points(skel: Skeleton3D, bone: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in skel.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null:
			continue
		var bind := -1
		for b in mi.skin.get_bind_count():
			var bind_name := mi.skin.get_bind_name(b)
			if bind_name == skel.get_bone_name(bone) or (bind_name.is_empty() and mi.skin.get_bind_bone(b) == bone):
				bind = b
		if bind < 0:
			continue
		var pose := mi.skin.get_bind_pose(bind)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var n := bones.size() / maxi(verts.size(), 1)
			for v in verts.size():
				for k in n:
					if bones[v * n + k] == bind and weights[v * n + k] > 0.5:
						out.append(pose * verts[v])
	return out


func _fail(why: String) -> Dictionary:
	report = {"version": VERSION, "ok": false, "mvp": true, "certified": false, "reason": why}
	return report


## Must be the LAST modifier on the skeleton: it reads the hand pose inside the
## modification stage, where earlier modifiers (the leg grounder moves pelvis and
## spine during the swing) are already applied. Outside that stage
## get_bone_global_pose() returns the unmodified animation pose, which put the
## club a hand-length off the rendered hand.
func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or _hand_i < 0:
		return
	for i in _local_rot:
		skel.set_bone_pose_rotation(int(i), _local_rot[i])
	if _club != null and is_instance_valid(_club):
		var hand_w: Transform3D = skel.global_transform * skel.get_bone_global_pose(_hand_i)
		_club.global_transform = hand_w * _club_in_hand


# --- finger and thumb pose (skeleton space, rest-relative) --------------------

## Flexion about the hand's anatomical across axis (v2). v1 used each bone's local
## X like the engine; on rigs whose finger bones are rolled (B's pinky, every E
## finger) local X is far from the hinge and the fingers curled sideways, which
## tilted B's shaft 43 deg and made the hand read as reversed. Rotating by +angle
## about `across` moves the finger's longitudinal toward volar (right-handed
## Basis(across, longitudinal, volar)), so no per-finger sign is needed.
func _set_fingers(skel: Skeleton3D, chains: Dictionary, _signs: Dictionary, canon: Dictionary, k: float) -> void:
	for finger in FINGERS:
		var chain: Array = chains[finger]
		for ji in 3:
			var bi: int = chain[ji]
			var rest: Quaternion = skel.get_bone_rest(bi).basis.get_rotation_quaternion()
			var axis_local: Vector3 = (skel.get_bone_global_rest(bi).basis.orthonormalized().inverse() * _across).normalized()
			var angle: float = deg_to_rad(float((canon[finger] as Array)[ji])) * k
			_local_rot[bi] = rest * Quaternion(axis_local, angle)


## Skeleton-space globals of every bone using _local_rot where set, rest otherwise.
func _fk(skel: Skeleton3D) -> Dictionary:
	var out := {}
	for i in skel.get_bone_count():
		var rest: Transform3D = skel.get_bone_rest(i)
		var local := rest
		if _local_rot.has(i):
			local = Transform3D(Basis(_local_rot[i] as Quaternion).scaled(rest.basis.get_scale()), rest.origin)
		var p := skel.get_bone_parent(i)
		out[i] = (out[p] as Transform3D) * local if p >= 0 else local
	return out


func _arc_fit(skel: Skeleton3D, chains: Dictionary) -> Dictionary:
	var g := _fk(skel)
	var centres := {}
	var clear_sum := 0.0
	var sum := Vector3.ZERO
	for finger in FINGERS:
		var c: Array = chains[finger]
		var a: Vector3 = g[c[0]].origin
		var b: Vector3 = g[c[1]].origin
		var d: Vector3 = g[c[2]].origin
		var cc := _circumcentre(a, b, d)
		if not bool(cc["ok"]):
			return {"ok": false}
		centres[finger] = cc["centre"]
		sum += cc["centre"]
		var thickness: float = b.distance_to(d) * FINGER_THICKNESS_OF_PHALANX
		clear_sum += float(cc["radius"]) - thickness
	return {
		"ok": true, "centre": sum / 4.0, "clearance": clear_sum / 4.0,
		"index_centre": centres["index"], "pinky_centre": centres["pinky"],
	}


static func _circumcentre(a: Vector3, b: Vector3, c: Vector3) -> Dictionary:
	var ab := b - a
	var ac := c - a
	var n := ab.cross(ac)
	var nn := n.length_squared()
	if nn < 1e-14:
		return {"ok": false}
	var o: Vector3 = a + (n.cross(ab) * ac.length_squared() + ac.cross(n) * ab.length_squared()) / (2.0 * nn)
	return {"ok": true, "centre": o, "radius": o.distance_to(a)}


func _thumb_tip(skel: Skeleton3D, thumb: Array[int], g: Dictionary) -> Vector3:
	var p2: Vector3 = g[thumb[1]].origin
	var p3: Vector3 = g[thumb[2]].origin
	return p3 + (p3 - p2).normalized() * p2.distance_to(p3) * float(Family.DISTAL_TIP_FRACTION)


## Bounded aim (cyclic, proximal to distal): each joint rotates its subtree toward
## the target, never more than THUMB_JOINT_MAX_DEG away from its rest rotation.
func _solve_thumb(skel: Skeleton3D, thumb: Array[int], target: Vector3) -> void:
	for it in THUMB_ITERS:
		for j in 3:
			var g := _fk(skel)
			var bi: int = thumb[j]
			var joint: Vector3 = g[bi].origin
			var tip := _thumb_tip(skel, thumb, g)
			var to_tip := tip - joint
			var to_tgt := target - joint
			if to_tip.length() < 1e-9 or to_tgt.length() < 1e-9:
				continue
			var q_world := Quaternion(to_tip.normalized(), to_tgt.normalized())
			var parent_i := skel.get_bone_parent(bi)
			var parent_basis: Basis = (g[parent_i] as Transform3D).basis.orthonormalized() if parent_i >= 0 else Basis.IDENTITY
			var cur_global: Basis = (g[bi] as Transform3D).basis.orthonormalized()
			var new_global := Basis(q_world) * cur_global
			var new_local: Quaternion = (parent_basis.inverse() * new_global).get_rotation_quaternion()
			var rest: Quaternion = skel.get_bone_rest(bi).basis.get_rotation_quaternion()
			var dev: float = rad_to_deg(rest.angle_to(new_local))
			if dev > THUMB_JOINT_MAX_DEG:
				new_local = rest.slerp(new_local, THUMB_JOINT_MAX_DEG / dev)
			_local_rot[bi] = new_local


func _reset_to_rest(skel: Skeleton3D) -> void:
	pass  # bind never writes the live pose; _process_modification applies _local_rot
