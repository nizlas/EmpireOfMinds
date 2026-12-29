# Basic Warrior v2: Smart Topology re-run (2026-10-25)

Package `basic-warrior-package-v2`. It uses the same five locked definitions and the same saved v1
images A–E (`../basic_warrior_v1/definitions/`, `../basic_warrior_v1/images/`). No new image jobs were run.
Each figure has a new Meshy image-to-3D generated directly with Smart Topology and a new Uthana
rig with fingers. The v1 package is unchanged and the v1 demo still runs from it.

## Run the demo (no provider access)

```
C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe --path C:\Users\nicla\development\EmpireOfMinds-basic-warrior\game res://dev/basic_warrior_demo/basic_warrior_demo_v2.tscn
```

Camera controls:

| Input | Action |
|---|---|
| left drag | orbit |
| middle drag or Shift+drag | pan |
| wheel | zoom |
| A/D | move along the row |
| R | frame the whole row |
| Space | pause |
| Backspace | restart the cycle |
| G | show or hide the references |

The v1 high-poly figures are not part of this demo and never stand in for a v2 slot. The two
references are hidden by default.

## Mandate and cost

The owner approved, in chat on 2026-10-25:

* five textured image-to-3D jobs at Meshy;
* one Uthana rig per usable result, at most five;
* no new images, subscriptions, top-ups or paid retries.

The owner also delegated the routine technical intermediate reviews of this batch to the agent.
The gate answers in the humanoid-gate ledger name "Claude (agent), not the owner" as observer. No
human review of these models is recorded.

Actual spend:

* **Meshy:** 75 credits, 5 × 15 credits as reported by the provider. The 15-credit price was checked
  on docs.meshy.ai/en/api/pricing before the run. The balance was 3136 before the run.
* **Uthana:** five rigs. Uthana reports no cost; the invoice decides, at most 0.90 USD per rig.

Details are in `budget_ledger.json` and `provenance.json`.

## Locked request, verified on the wire

The adapter (`tools/assetgen/providers/meshy.py`) was checked against docs.meshy.ai/en/api/image-to-3d
before any paid call. The request is:

* `model_type: "smart-topology"`
* `ai_model: "meshy-t2.5"`
* `target_polycount: 6000`
* `topology: "triangle"`
* `texture_resolution: "2k"`
* `pose_mode: "a-pose"`
* the remesh fields are omitted, because Smart Topology ignores them.

The adapter refuses any silent substitution: `latest`, a standard model, a polycount out of range,
`quad`, or remesh fields. A focused test checks the serialized POST body
(`tools/assetgen/tests/test_character_pipeline.py -k smart`). Each job manifest records the
`request_parameters` exactly as sent. Credentials and signed URLs are not stored.

## Result

| Slot | Model | Requested | Body triangles | Rigged triangles | Rig | Grip / animation |
|---|---|---|---|---|---|---|
| A | meshy-t2.5 smart-topology | 6000 | 5567 | 5567 | 52 joints, fingers | MVP grip holds; swing and loop OK |
| B | meshy-t2.5 smart-topology | 6000 | 6030 | 6030 | 52 joints, fingers | MVP grip holds; swing and loop OK |
| C | meshy-t2.5 smart-topology | 6000 | 6318 | 6318 | 52 joints, fingers | MVP grip holds; swing and loop OK after the hips fix; large hands in the mesh |
| D | meshy-t2.5 smart-topology | 6000 | 5861 | 5861 | 52 joints, fingers | MVP grip holds; swing and loop OK after the hips fix |
| E | meshy-t2.5 smart-topology | 6000 | 6318 | 6318 | 52 joints, fingers | MVP grip holds; swing and loop OK |

Triangles are counted over every mesh part with `tools/basic_warrior/count_triangles.py`, before and
after rigging. The demo labels show the count it measures in the loaded model.

D passed the humanoid gate this time, with arm span over height of 0.63. C was generated with its
arms raised close to a T-pose (0.98); it is inside the gate band.

Strict hand certification was not run for v2. It is diagnostic only. The grip is the labelled MVP
grip and is not certified.

## General fixes needed (no per-figure cases)

* **Hips position track** (`presentation/world/basic_warrior_visual.gd`). The clip library's Hips
  position track is no longer applied.
  * The retarget import sets `motion_scale` 0 on rigs rooted at the hips, which covers every v1 rig
    and v2 A, B and E. There the track already had no effect.
  * It sets `motion_scale` 1 on rigs rooted at the feet (v2 C and D). There the animated pelvis
    floated a hip height above the rest pose the grounder measures from, and the figures sank to
    their knees.
  * Godot refuses `motion_scale` 0 if set at runtime, so the track is dropped instead.
* **Demo visibility.** The hidden references now also hide their equipment. Their controllers are
  plain `Node`s, which do not pass visibility down.
* **Demo options:**
  * `manifest_path` export and `basic_warrior_demo_v2.tscn`;
  * a triangle count line in each label;
  * `--no-references` for verification runs;
  * `--target_up` for the camera.

## Review done (agent, not the owner)

* **Sequences:** real playback with the row at game zoom and each figure close up, through two full
  cycles (9.6 s at 0.4 s steps).
* **Close-ups:** hands at idle and in the follow-through.
* **Low side view:** the whole row, to compare heights and ground contact.
* **Checked:** grip, club orientation, ground contact, knees and the loop transition. C and D sank
  into the ground until the hips fix and were reviewed again afterwards.
* **Not reviewed:** no dense frame stepping was needed after the fix.

## Files

* `rigs/`: the Uthana rigs and their `.import` files (humanoid retarget written by `bw_prepare.gd`).
* `meshes/<unit>/`: the Smart Topology body GLB and Meshy's four thumbnails.
* `gate/`: humanoid-gate reports.
* `plans/`: rig plans.
* `submissions/`: submit and poll records.
* `demo_manifest.json`, `budget_ledger.json`, `provenance.json`.

An archive outside temporary folders, with SHA-256 sums, is at
`C:\Users\nicla\development\EmpireOfMinds-asset-archive\basic_warrior_v2_2026-10-25\`:

* `package/` holds this folder;
* `raw_provider_outputs/` holds the 10 jobs' outputs and manifests;
* `SHA256SUMS.txt` holds the sums.
