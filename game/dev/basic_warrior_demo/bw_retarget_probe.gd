# Basic Warrior MVP: controlled test of the source-side retarget import (version
# basic-warrior-retarget-probe-v1). Diagnostic; changes no shared asset.
#
#   --write   copy the A1 Meshy source GLB into probe variants and write each
#             variant's .import (identical to the A1 source settings except the
#             one setting under test); run `godot --import` afterwards
#   --measure play each variant's Left_Slash on the A1 Uthana target and on the
#             source rig itself and print the foot rotation relative to rest
#
#   godot --headless --path game -s res://dev/basic_warrior_demo/bw_retarget_probe.gd -- --write|--measure
extends SceneTree

const Native = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a1/uthana_a1_native_import.gd")
const DIR := "res://artifacts/basic_warrior_v1/retarget_probe/"
const GAME_GLB := "res://assets/prototype/3d/units/generated_warrior/generated_warrior_3d.glb"

## name -> settings overrides on top of Native._meshy_skeleton_node_settings()
const VARIANTS := {
	"v0_current": {},
	"v1_no_fix_silhouette": {"retarget/rest_fixer/fix_silhouette/enable": false},
	"v2_fix_silhouette_except_feet": {"retarget/rest_fixer/fix_silhouette/filter": [&"LeftFoot", &"RightFoot", &"LeftToes", &"RightToes"]},
}
## profile bone -> child profile bone (segment direction compared between rigs)
const SEGMENTS := {
	"LeftUpperArm": "LeftLowerArm", "RightUpperArm": "RightLowerArm",
	"LeftLowerArm": "LeftHand", "RightLowerArm": "RightHand",
	"LeftUpperLeg": "LeftLowerLeg", "RightUpperLeg": "RightLowerLeg",
	"LeftLowerLeg": "LeftFoot", "RightLowerLeg": "RightFoot",
	"LeftFoot": "LeftToes", "RightFoot": "RightToes",
	"Spine": "Neck",
}


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--write" in args:
		_write()
	if "--measure" in args:
		_measure()
	quit(0)


func _write() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var src := FileAccess.get_file_as_bytes(Native.MESHY_SOURCE_GLB)
	var src_cfg := ConfigFile.new()
	src_cfg.load(ProjectSettings.globalize_path(Native.MESHY_SOURCE_GLB) + ".import")
	for name in VARIANTS:
		var glb: String = DIR + name + ".glb"
		var f := FileAccess.open(glb, FileAccess.WRITE)
		f.store_buffer(src)
		f.close()
		var cfg := ConfigFile.new()
		for section in src_cfg.get_sections():
			if section == "remap" or section == "deps":
				continue
			for key in src_cfg.get_section_keys(section):
				cfg.set_value(section, key, src_cfg.get_value(section, key))
		cfg.set_value("remap", "importer", "scene")
		cfg.set_value("remap", "importer_version", 1)
		cfg.set_value("remap", "type", "PackedScene")
		cfg.set_value("deps", "source_file", glb)
		var sub: Dictionary = (cfg.get_value("params", "_subresources", {}) as Dictionary).duplicate(true)
		var node: Dictionary = (sub["nodes"] as Dictionary)[Native.SKELETON_NODE_KEY]
		for k in VARIANTS[name]:
			node[k] = VARIANTS[name][k]
		cfg.set_value("params", "_subresources", sub)
		cfg.save(ProjectSettings.globalize_path(glb) + ".import")
		print("probe: wrote %s with %s" % [glb, str(VARIANTS[name])])


func _measure() -> void:
	var game: Node3D = (load(GAME_GLB) as PackedScene).instantiate()
	root.add_child(game)
	var gp := Native.find_animation_player(game)
	var gs := Native.find_skeleton(game)
	gp.play("Left_Slash")
	gp.pause()
	for name in VARIANTS:
		var packed := load(DIR + name + ".glb") as PackedScene
		if packed == null:
			print("probe: %s not imported" % name)
			continue
		var srcnode: Node = packed.instantiate()
		var sp := Native.find_animation_player(srcnode)
		var anim: Animation = sp.get_animation("Left_Slash").duplicate(true)
		srcnode.free()
		var a1: Node3D = (load(Native.UTHANA_TARGET_GLB) as PackedScene).instantiate()
		root.add_child(a1)
		var sk := Native.find_skeleton(a1)
		var p := AnimationPlayer.new()
		a1.add_child(p)
		var lib := AnimationLibrary.new()
		lib.add_animation("Left_Slash", anim)
		p.add_animation_library("p", lib)
		p.play("p/Left_Slash")
		p.pause()
		for t in [0.0, 0.5, 1.2, 2.0]:
			p.seek(t, true)
			gp.seek(t, true)
			sk.force_update_all_bone_transforms()
			gs.force_update_all_bone_transforms()
			var line := "probe %-30s t=%.1f " % [name, t]
			for b in SEGMENTS:
				line += "%s %.0f " % [b.replace("Left", "L").replace("Right", "R").replace("Upper", "U").replace("Lower", "Lo"), _seg_diff(gs, sk, b, SEGMENTS[b])]
			print(line)
		a1.free()
	game.free()


## Angle (deg) between the world direction of one segment on the source rig and on
## the retargeted A1 rig, each rig first turned to face +Z by its own feet.
func _seg_diff(src: Skeleton3D, dst: Skeleton3D, bone: String, child: String) -> float:
	var ds := _seg_dir(src, Native.MESHY_PROFILE_MAP.get(bone, bone), Native.MESHY_PROFILE_MAP.get(child, child))
	var dd := _seg_dir(dst, bone, child)
	if ds == Vector3.ZERO or dd == Vector3.ZERO:
		return NAN
	return rad_to_deg(ds.angle_to(dd))


func _seg_dir(sk: Skeleton3D, bone: String, child: String) -> Vector3:
	var a := sk.find_bone(bone)
	var b := sk.find_bone(child)
	if a < 0 or b < 0:
		return Vector3.ZERO
	var fwd := sk.global_transform.basis * Native.measure_forward_xz(sk)
	var yaw := atan2(fwd.x, fwd.z)
	var d: Vector3 = sk.global_transform.basis * (sk.get_bone_global_pose(b).origin - sk.get_bone_global_pose(a).origin)
	return d.rotated(Vector3.UP, -yaw).normalized()


## Angle between the foot bone's animated global orientation and its global rest.
func _foot_rot(sk: Skeleton3D, bone: String) -> float:
	var i := sk.find_bone(bone)
	if i < 0:
		return NAN
	var a: Quaternion = sk.get_bone_global_pose(i).basis.get_rotation_quaternion()
	var r: Quaternion = sk.get_bone_global_rest(i).basis.get_rotation_quaternion()
	return rad_to_deg(a.angle_to(r))
