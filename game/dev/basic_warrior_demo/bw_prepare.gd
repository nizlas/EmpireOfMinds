# Basic Warrior MVP: offline preparation steps (no provider calls).
# Version basic-warrior-prepare-v1.
#
#   --extract-anim
#       Extract the shared clips (the game's six semantic clips) from the A1
#       Meshy source, which Godot already imports with the humanoid retarget
#       (GeneralSkeleton bone names), into the package's animation library.
#   --write-rig-import=<res://...glb>
#       Write the rig's .import with the same humanoid retarget settings the A1
#       Uthana target uses, mapping profile bones to the rig's ACTUAL bone names
#       (Uthana rigs name bones mixamorig_* or mixamorig:*). Run `godot --import`
#       afterwards. The GLB itself is never modified.
#
#   godot --headless --path game -s res://dev/basic_warrior_demo/bw_prepare.gd -- <step>
extends SceneTree

const Native = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a1/uthana_a1_native_import.gd")
const PACKAGE := "res://artifacts/basic_warrior_v1/"
const LIBRARY_PATH := PACKAGE + "animation/bw_shared_swing_library.res"
const CLIPS := ["Idle_3", "Walking", "Running", "Left_Slash", "Hit_Reaction_1", "Dead"]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var code := 0
	for a in OS.get_cmdline_user_args():
		if a == "--write-source-import":
			# Re-applies the shared A1 source import settings (Native) to the
			# Meshy source copy; run `godot --import` afterwards.
			var ok: bool = Native._write_source_animation_library_import()
			print("bw_prepare: source import rewritten (%s)" % ("ok" if ok else "FAILED"))
			code = maxi(code, 0 if ok else 2)
		elif a == "--extract-anim":
			code = maxi(code, _extract())
		elif a.begins_with("--write-rig-import="):
			code = maxi(code, _write_rig_import(a.get_slice("=", 1)))
	quit(code)


func _extract() -> int:
	var loaded: Resource = load(Native.MESHY_SOURCE_GLB)
	var player: AnimationPlayer = null
	var root: Node = null
	if loaded is PackedScene:
		root = (loaded as PackedScene).instantiate()
		player = Native.find_animation_player(root)
	if player == null:
		push_error("bw_prepare: no AnimationPlayer in the retargeted Meshy source")
		return 2
	var lib := AnimationLibrary.new()
	for clip in CLIPS:
		if not player.has_animation(clip):
			push_error("bw_prepare: clip %s missing; available %s" % [clip, str(player.get_animation_list())])
			return 2
		var anim: Animation = player.get_animation(clip).duplicate(true)
		lib.add_animation(clip, anim)
		var bones := {}
		for t in anim.get_track_count():
			bones[str(anim.track_get_path(t)).get_slice(":", 1)] = true
		print("bw_prepare: %s length %.3f s, %d tracks, bones %s" % [clip, anim.length, anim.get_track_count(), str(bones.keys().slice(0, 6))])
	root.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PACKAGE + "animation"))
	var err := ResourceSaver.save(lib, LIBRARY_PATH)
	print("bw_prepare: saved %s (%s)" % [LIBRARY_PATH, "ok" if err == OK else "error %d" % err])
	return 0 if err == OK else 2


func _write_rig_import(glb: String) -> int:
	var packed: PackedScene = load(glb) as PackedScene
	if packed == null:
		push_error("bw_prepare: cannot load %s" % glb)
		return 2
	var root: Node = packed.instantiate()
	var sk: Skeleton3D = Native.find_skeleton(root)
	if sk == null:
		root.free()
		push_error("bw_prepare: no skeleton in %s" % glb)
		return 2
	var names := {}
	for i in sk.get_bone_count():
		names[sk.get_bone_name(i)] = true
	var sk_path := str(root.get_path_to(sk))
	root.free()
	# Already renamed by an earlier retarget import: nothing to map.
	if names.has("Hips") and names.has("RightHand"):
		print("bw_prepare: %s already has the shared skeleton names" % glb)
		return 0
	var mapping := {}
	var missing: Array = []
	for profile_name in Native.UTHANA_PROFILE_MAP.keys():
		var suffix: String = str(Native.UTHANA_PROFILE_MAP[profile_name]).trim_prefix("mixamorig_")
		var found := ""
		for prefix in ["mixamorig_", "mixamorig:", "mixamorig1:", ""]:
			if names.has(prefix + suffix):
				found = prefix + suffix
				break
		if found.is_empty():
			missing.append(profile_name)
		else:
			mapping[profile_name] = found
	for req in Native.REQUIRED_PROFILE_BONES:
		if missing.has(req):
			push_error("bw_prepare: %s lacks required humanoid bone %s" % [glb, req])
			return 3
	var settings: Dictionary = Native._uthana_skeleton_node_settings()
	settings["retarget/bone_map"] = Native.build_bonemap(mapping)
	var import_path := ProjectSettings.globalize_path(glb) + ".import"
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(import_path):
		cfg.load(import_path)
	cfg.set_value("remap", "importer", "scene")
	cfg.set_value("remap", "importer_version", 1)
	cfg.set_value("remap", "type", "PackedScene")
	cfg.set_value("deps", "source_file", glb)
	Native._set_common_scene_params(cfg)
	cfg.set_value("params", "_subresources", {"nodes": {"PATH:" + sk_path: settings}})
	cfg.set_value("params", "gltf/naming_version", 2)
	cfg.set_value("params", "gltf/embedded_image_handling", 1)
	var err := cfg.save(import_path)
	print("bw_prepare: wrote %s.import (skeleton %s, %d mapped, optional missing %s)" % [glb, sk_path, mapping.size(), str(missing)])
	return 0 if err == OK else 2
