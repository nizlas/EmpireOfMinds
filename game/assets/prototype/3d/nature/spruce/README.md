# Spruce (forest in the 3D match)

- **Model:** `spruce.glb`, a byte-identical copy of the owner's `spruce_remesh_3700.glb` (SHA-256 `f2a95fb8e603f0a646d759fd4e78527ee2c350d665b0fe6a395660721f514c25`).
- **Origin:** supplied by the project owner on 2026-12-31. Exported from Meshy after a remesh of a high-detail spruce, without Resize. Prompt, task id and Meshy plan/licence terms were not supplied and are not recorded here.
- **Content:** one mesh, one surface, 3,757 vertices, 2,882 triangles, one double-sided opaque material, three 2048x2048 textures (base colour, normal, metallic/roughness), 9.4 MB. No skeleton or animation.
- **Import:** the extracted textures are limited to 512 pixels (`process/size_limit`), VRAM-compressed, with mipmaps. The files themselves keep full resolution.
- **Use:** `game/presentation/world/world_forest_view.gd` scales the model to `TREE_HEIGHT` and draws every tree from one shared mesh and material (MultiMesh). No collision.
- **Status:** prototype asset, replaceable. Gameplay must not depend on it.
