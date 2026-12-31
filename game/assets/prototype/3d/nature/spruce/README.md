# Spruce (forest in the 3D match)

- **Model:** `spruce.glb`, a byte-identical copy of the owner's `spruce_remesh_3700.glb` (SHA-256 `f2a95fb8e603f0a646d759fd4e78527ee2c350d665b0fe6a395660721f514c25`).
- **Origin:** supplied by the project owner on 2026-12-31. Exported from Meshy after a remesh of a high-detail spruce, without Resize. Prompt, task id and Meshy plan/licence terms were not supplied and are not recorded here.
- **Content:** one mesh, one surface, 3,757 vertices, 2,882 triangles, one double-sided opaque material, three 2048x2048 textures (base colour, normal, metallic/roughness), 9.4 MB. No skeleton or animation.
- **Import:** the extracted textures are limited to 512 pixels (`process/size_limit`), VRAM-compressed, with mipmaps. The files themselves keep full resolution.
- **Level of detail:** `spruce_import.gd` runs when Godot imports the model (`import_script/path`) and replaces Godot's own simpler level with four made from the shape alone: 1,440, 713, 351 and 173 triangles. Full detail is unchanged. Nothing is computed at match start. After pulling a change to the script or its setting, import once: open the project in the editor or run Godot with `--import`.
- **Use:** `game/presentation/world/world_forest_view.gd` scales the model to `TREE_HEIGHT` and draws the trees with one MultiMesh per forest tile, all sharing one mesh and material. No collision.
- **Status:** prototype asset, replaceable. Gameplay must not depend on it.
