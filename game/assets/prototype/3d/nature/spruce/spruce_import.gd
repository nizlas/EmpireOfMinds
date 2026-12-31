# Import step for spruce.glb (import_script/path in spruce.glb.import).
#
# Godot's own LOD stops at 1,494 triangles for this model, with an error so large that
# the level is never shown: the texture layout is split into some 600 islands and the
# simplifier does not move points where islands meet. This step replaces that level
# with simpler ones made from the shape alone. Full detail, normals, tangents and
# material stay exactly as imported; only the list of simpler levels is new.
#
# Known cost: the simpler levels stretch the texture over island borders.
@tool
extends EditorScenePostImport


func _post_import(scene: Node) -> Object:
	for part in scene.find_children("*", "MeshInstance3D", true, false):
		part.mesh = with_shape_levels(part.mesh)
	return scene


static func with_shape_levels(mesh: ArrayMesh) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var levels := _shape_levels(arrays)
	var out := _with_levels(mesh, levels, {})
	# The shadow mesh has one vertex per position: same triangles, other numbers.
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var shadow_positions: PackedVector3Array = mesh.shadow_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shadow_index_at := {}
	for i in shadow_positions.size():
		shadow_index_at[shadow_positions[i]] = i
	var shadow_index := {}
	for i in positions.size():
		shadow_index[i] = shadow_index_at[positions[i]]
	out.shadow_mesh = _with_levels(mesh.shadow_mesh, levels, shadow_index)
	return out


# [[error, triangle corners], ...], from finest to simplest.
static func _shape_levels(arrays: Array) -> Array:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	# Without texture coordinates and with equal normals, only the shape counts.
	var same_normals := PackedVector3Array()
	same_normals.resize(positions.size())
	same_normals.fill(Vector3.UP)
	var shape := []
	shape.resize(Mesh.ARRAY_MAX)
	shape[Mesh.ARRAY_VERTEX] = positions
	shape[Mesh.ARRAY_NORMAL] = same_normals
	shape[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, shape)
	importer.generate_lods(20.0, 60.0, [])
	var copies := {}  # position -> every vertex there, one per texture island
	for i in positions.size():
		copies.get_or_add(positions[i], []).append(i)
	var levels := []
	for i in importer.get_surface_lod_count(0):
		levels.append([
			importer.get_surface_lod_size(0, i),
			_keep_texture_together(importer.get_surface_lod_indices(0, i), positions, uvs, copies),
		])
	return levels


# For every triangle, the vertex copies whose texture coordinates lie closest together.
static func _keep_texture_together(corners: PackedInt32Array, positions: PackedVector3Array, uvs: PackedVector2Array, copies: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in range(0, corners.size(), 3):
		var best := [corners[t], corners[t + 1], corners[t + 2]]
		var shortest := INF
		for a in copies[positions[corners[t]]]:
			for b in copies[positions[corners[t + 1]]]:
				var ab := uvs[a].distance_to(uvs[b])
				if ab >= shortest:
					continue
				for c in copies[positions[corners[t + 2]]]:
					var around := ab + uvs[b].distance_to(uvs[c]) + uvs[c].distance_to(uvs[a])
					if around < shortest:
						shortest = around
						best = [a, b, c]
		out.append_array(PackedInt32Array(best))
	return out


# The mesh with its vertex data untouched and `levels` as its LOD list. `renumber`
# maps vertex numbers when the mesh has other vertices than the levels were made for.
static func _with_levels(mesh: ArrayMesh, levels: Array, renumber: Dictionary) -> ArrayMesh:
	var surfaces: Array = mesh.get("_surfaces").duplicate(true)
	var lods := []
	for level in levels:
		var corners: PackedInt32Array = level[1]
		var data := PackedByteArray()
		data.resize(corners.size() * 2)  # 16-bit indices: the model has under 65,536 vertices
		for i in corners.size():
			data.encode_u16(i * 2, renumber.get(corners[i], corners[i]))
		lods.append_array([level[0], data])
	surfaces[0]["lods"] = lods
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	out.set("_surfaces", surfaces)
	return out
