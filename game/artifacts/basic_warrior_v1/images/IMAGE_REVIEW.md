# Basic Warrior v1 — image review before the paid mesh step

Status: **OWNER APPROVED 2026-10-24 as MVP input (see below).**
The mesh step (`character-3d --confirm-visual-review`) is not run until the owner
has answered for each image.

| # | profile | image | image job | cost |
|---|---|---|---|---|
| 1 | A Floddalens milis | `bw_v1_a_river_valley_militia__image.png` | `meshy_character_image_a1_bf5a3592a954` | 9 credits |
| 2 | B Skogsbygdens jägarkrigare | `bw_v1_b_forest_hunter_warrior__image.png` | `meshy_character_image_a1_da243bfcf4b2` | 9 credits |
| 3 | C Höglandets byvakt | `bw_v1_c_highland_village_guard__image.png` | `meshy_character_image_a1_20ff3bba5537` | 9 credits |
| 4 | D Slättens vandrande krigare | `bw_v1_d_dry_plains_wanderer__image.png` | `meshy_character_image_a1_080fffb0c90f` | 9 credits |
| 5 | E Kustens arbetskrigare | `bw_v1_e_coastal_work_warrior__image.png` | `meshy_character_image_a1_017d04d39caa` | 9 credits |

The checks a person must verify by eye on each image
(`tools/assetgen/character_pipeline.py` `CHARACTER_IMAGE_VISUAL_CHECKS`):

1. one full-body humanoid, front view, nothing cropped
2. neutral A-pose: straight arms held away from the body, legs separated
3. all ten fingers visible and separated, thumbs held away from the palms
4. bare hands and bare wrists on both arms; no gloves, bracers or held objects
5. clothing, hair and straps do not prevent the separation the rig needs
6. plain background, no ground shadow, no text (the background is transparent;
   viewers show it as black)

Next step after approval, per approved image: one mesh job, 30 credits
(`latest`, remesh 30,000 triangles, 2K texture, no PBR, A-pose), chained from the
image task. Five mesh jobs bring the batch to 195 of 195 Meshy credits. Dry-run
plans: `../plans/*__mesh_plan_unconfirmed.json`.

Owner answers (filled in only from the owner's own words):

| # | answer | date |
|---|---|---|
| 1 | approved as MVP input | 2026-10-24 |
| 2 | approved as MVP input | 2026-10-24 |
| 3 | approved as MVP input | 2026-10-24 |
| 4 | approved as MVP input | 2026-10-24 |
| 5 | approved as MVP input | 2026-10-24 |

Owner's words (2026-10-24): "Jag godkänner de fem befintliga bilderna A–E som input till detta MVP-prov, inklusive den dokumenterade risken med tätt placerade fingrar."

## Changed MVP workflow for this batch only

The owner replaced the routine human intermediate reviews of this batch (mesh and
rig gate confirmations) with the agent's technical checks; the owner's own visual
review happens in the map demo. This does not mean the owner has reviewed the
anatomy of the meshes or rigs. Every confirmation the agent records for this batch
names the agent as observer. The strict certification path and every provider
requirement are unchanged.
