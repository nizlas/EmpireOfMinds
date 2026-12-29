# Basic Warrior v1 — local MVP package

Package `basic-warrior-package-v1`, template `basic-warrior-template-v1`
(`docs/ASSET_REQUEST_PACKS/BASIC_WARRIOR_V1.md`). Worktree
`C:\Users\nicla\development\EmpireOfMinds-basic-warrior`, branch
`demo/basic-warrior-mvp`, base `1492a1a` (main HEAD on 2026-10-24) plus the
uncommitted C2t.5 generation tooling copied from the experiment tree
(`tools/assetgen/*`, `tools/basic_warrior/run_assetgen_with_project_env.py`).
Nothing committed or pushed.

## Contents

| path | what |
|---|---|
| `definitions/bw_v1_*.json` | five unit definitions, locked 2026-10-24 before any image (warrior stats, gameplay variation an open gap) |
| `prompts/` | rendered final prompts + `prompt_lock_manifest.json` (definition, template, contract and prompt SHA-256) |
| `plans/` | dry-run image plans made without credentials (free, nothing sent) |
| `animation/bw_shared_swing_library.res` | `Left_Slash` + `Idle_3`, extracted from the A1 retargeted Meshy source by `res://dev/basic_warrior_demo/bw_prepare.gd` |
| `placeholders/` | existing provider rigs (August, R0-B, N1) shown in empty slots, labelled PLATSHÅLLARE; N1 also as an extra reference outside the five |
| `rigs/` | (after generation) one rigged GLB per unit, named `<unit_id>.glb` |
| `images/`, `meshes/` | (after generation) the actual images, meshes and textures |
| `provenance.json` | (after generation) job ids, provider parameters, consumed cost, file hashes |
| `cache/grounding_cache.json` | derived sole-grounding offsets per rig hash; safe to delete (recomputed, no provider) |
| `demo_manifest.json` | what the demo loads per slot |

## Run the demo (no provider access needed)

```
C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe --path C:\Users\nicla\development\EmpireOfMinds-basic-warrior\game res://dev/basic_warrior_demo/basic_warrior_demo.tscn
```

A slot whose rig is missing shows its labelled placeholder, or a red marker when
that is missing too. The demo has no provider code path.

## Outcome (2026-10-24)

| unit | status | cost |
|---|---|---|
| A Floddalens milis | rigged, in demo | 9 + 30 credits, rig ≤ 0.90 USD |
| B Skogsbygdens jägarkrigare | rigged, in demo | 9 + 30 credits, rig ≤ 0.90 USD |
| C Höglandets byvakt | rigged, in demo | 9 + 30 credits, rig ≤ 0.90 USD |
| D Slättens vandrande krigare | FAILED at the humanoid gate before rigging (arm span/height 0.80, between the A- and T-pose bands); slot marked red, not replaced | 9 + 30 credits, no rig |
| E Kustens arbetskrigare | rigged, in demo | 9 + 30 credits, rig ≤ 0.90 USD |

Spent: 195 of 195 Meshy credits (provider-reported); Uthana 4 rigs, at most
3.60 USD (Uthana reports no cost; the invoice decides). Details and file hashes:
`provenance.json`, `budget_ledger.json`. The owner approved the five images and,
for this batch only, replaced the routine human intermediate reviews with the
agent's technical checks (`images/IMAGE_REVIEW.md`); the gate confirmations name
the agent as observer. Verified: a restart with every provider variable removed
loads all rigs from this package in about 11 s.

## Demo v2 integration correction (2026-10-25)

The v1 demo replaced working paths with simpler ones and was visually rejected.
v2 reconnects what already worked:

* **Grip:** the club only through the A2 certified power grip
  (`equipment_assembler.gd` + `power_grip_1h_engine.gd` + certified fixture). The
  hand-fixture ingest skipped in v1 (`--no-ingest-rig`) was run offline for the four
  rigs (`ingest/`); compiler v4 refused all four at fixture compilation (A
  `PAD_PATCH_AMBIGUOUS`, B `THUMB_SURFACE_CANDIDATES_MISSING`, C and E
  `NAIL_PATCH_AMBIGUOUS`). They are shown WITHOUT a club, labelled "grepp blockerat".
  The palm-socket fallback is withdrawn. Reference a1 shows the certified grip
  working through the whole swing.
* **Feet:** the A1 source import's Fix Silhouette also re-rested the feet, adding
  ~35 deg of plantar flexion to every retargeted clip (`dev/basic_warrior_demo/bw_retarget_probe.gd`).
  The shared import now excludes feet and toes from Fix Silhouette
  (`uthana_a1_native_import.gd`); arms keep their fix; the swing library was
  re-extracted (old one in `animation/superseded_fix_silhouette_feet/`).
* **Ground contact:** the game's `WorldUnitLegGrounder` on every rig, via the
  humanoid bone names and a measured bind sole height (`set_rest_sole_height`;
  default 0 keeps every existing rig unchanged).
* **Playback and scale:** Idle_3 → Left_Slash → Idle_3 with the game's 0.28 s
  blend on one clock; figures normalised to the game warrior's hip height.

Before/after images: `review/`.

## Demo v2.1: MVP grip (2026-10-25, owner mandate)

The owner replaced "no club when the ingest refuses" with a labelled MVP grip.
A, B, C and E carry the club through `dev/basic_warrior_demo/mvp_club_grip.gd`
(`basic-warrior-mvp-grip-v1`): it reuses the family bone map, the
HumanoidHandProfile frame, the canonical power-grip flexion and the engine's
flexion-sign rule; the MVP parts are one flexion scale per hand fitted to the
shaft radius, the shaft placed through the curled fingers' arc centres, a bounded
thumb closure, and a finger whose sign is ambiguous borrowing its hand's agreed
sign (E's pinky). It is NOT a certificate; the strict refusals stay recorded per
slot. The grip modifier runs after the leg grounder and places the club inside
the modification stage (outside it Godot returns the unmodified pose, which put
clubs a hand-length off; the game's own equipment follows that way and the game
reference's club shows the same offset during the swing).

Triangles: bodies A 30,688, B 30,924, C 31,022, E 31,031 (D mesh 31,030) against
the ~6,000 direction; club 1,080 against ~1,000. Not optimised in this slice.

## Batch budget (approved 2026-10-24)

| step | jobs | unit price | total |
|---|---|---|---|
| Meshy text-to-image, gpt-image-2 | 5 | 9 credits (documented, C2t.5 actual 9) | 45 credits |
| Meshy image-to-3D, textured 2K, remesh | 5 | 30 credits (documented, C2t.5 actual 30) | 150 credits |
| Uthana auto-rig with fingers | 5 | 0.15 USD, or 0.90 USD if also billed as character generation (C2t.5 ambiguity) | 0.75 to 4.50 USD |

Proposed hard cap: **195 Meshy credits and 4.50 USD Uthana**, exactly five jobs per
step, zero retries. A failed job leaves its slot marked failed with the reason; any
retry, top-up or subscription needs separate approval.

## Generation order (per unit, behind the existing three barriers)

1. `character-image` with the rendered prompt; plan re-made through the key
   wrapper, confirmed by digest.
2. Owner visual review of the image (the `CHARACTER_IMAGE_VISUAL_CHECKS`), then
   `character-3d --confirm-visual-review`.
3. Humanoid gate and its human confirmations, then `autorig`.
4. Copy the rig to `rigs/<unit_id>.glb`, run `bw_prepare.gd --write-rig-import=...`
   and `godot --import`; record hashes and costs in `provenance.json`.

## Demo v2.2 (2026-10-25): hand, feet, view

* Hand: the hand bone is identical on all four rigs (retarget is not the cause)
  and each rig's anatomical hand frame matches its bone; B's club was 43 deg off
  the others because grip v1 flexed fingers about bone-local X, which is far
  from the hinge on B's pinky and on every E finger (closing 0.55 / 0.20). Grip
  v2 flexes about the hand's across axis; club axes now agree within 2-6 deg.
* Feet and knee (frame traces `--trace`, tools/basic_warrior/analyse.py): with the
  grounder off, knees move at most ~210 deg/s and no foot teleports. With it, the
  combat-support mode (1) dropped every plant on attack start (feet jumped 7 u/s
  in one frame) and let grounded feet follow the idle->attack crossfade, and (2)
  switched forced contact 0/1 at a hard threshold (knee 1700-2500 deg/s). Now
  support feet stay planted until the animation lifts them, the support weight is
  graded and rate-limited, and it fades out after the attack. Knee peaks 216-454
  deg/s; planted feet 0.13-0.25 u/s (E 0.68); the left foot's authored step stays.
* View: references hidden by default, G toggles them.
Sequences: `review/v22_sheet_*.png` (real playback, 0.25 s steps, two cycles).

## Demo v2.3 (2026-10-25): front-knee lifts removed

Both lifts were on the LEFT (front) leg of all four figures, added by the leg
grounder, not by the clip: at the strike (~0.55 s into the swing, foot +30 mm,
knee 99 deg) and in the follow-through (1.4-2.1 s, foot +67 mm, knee 78 deg),
while without the grounder that foot stays 6-16 mm above the other with the knee
at 114-126 deg. The retargeted swing holds BOTH feet above rest; the absolute-lift
rule marked the front foot a swing foot, the pelvis dropped for the planted back
foot and the front knee rose. Fix (world_unit_leg_grounder.gd): in combat the
lift is measured above the lower foot. The clip's slide-step (both feet ~12 cm,
stance 4 -> 26 cm) became a locked narrow stance with that fix alone, so an
opt-in stance step (`stance_steps_enabled`, on only in the demo) moves a planted
anchor with a low arc when the animated foot is > 0.2 leg away, one foot at a
time, also back to the idle stance after the swing. Dense sequences (1/30 s of
game time): `review/v23_sheet_*.png`.

## Status at the demo checkpoint (2026-10-25)

* A, B, C and E: rigged; visually accepted by the owner as MVP grips (labelled MVP
  grip, NOT certified). The strict hand-fixture ingest refused all four; that
  certification track is separate and unchanged.
* D: stopped before rigging (humanoid gate pose check, arm span/height 0.80).
* The procedural stance steps (`stance_steps_enabled`) are enabled only in the
  demo at this checkpoint.
* Committed with the checkpoint: code, docs, tools, definitions, prompts, plans,
  gate/ingest/submission records, images, meshes, rigs (+ their .import retarget
  settings), the swing library, manifests, provenance. Not committed (archived
  only, see below): review images, placeholder copies, retarget probe variants.
* Archive outside temporary folders, with SHA-256 sums:
  `C:\Users\nicla\development\EmpireOfMinds-asset-archive\basic_warrior_v1_2026-10-25\`
  (`package/` = this folder in full, `raw_provider_outputs/` = the git-ignored
  `artifacts/assetgen/jobs/*/outputs/` of the 14 jobs, `SHA256SUMS.txt`).
* The native terrain extension (`game/bin/`, git-ignored build output) is copied
  from the main checkout; without it the demo solves the terrain in GDScript
  (about a minute slower), no provider involved.

## Game integration (2026-10-25, dev override)

The accepted MVP behaviour runs in the game's real unit path, from one shared
implementation:

* `presentation/world/basic_warrior_visual.gd` (`basic-warrior-visual-v1`) sets
  up a figure for both the demo (v3) and `WorldUnitsView`: rig, the package clip
  library (`animation/bw_shared_swing_library.res`, now all six game clips:
  Idle_3, Walking, Running, Left_Slash, Hit_Reaction_1, Dead, extracted from the
  same A1 retargeted source; names equal the generated_warrior GLB, so the game's
  remap is the identity), hip-height normalisation, facing -Z, the sole plane,
  the MVP club and the grounder settings.
* `presentation/world/basic_warrior_mvp_club_grip.gd`: the MVP grip, moved out of
  `dev/` (the generic `presentation/equipment/` directory holds no unit-specific
  file). Still labelled MVP, never certified.
* `WorldUnitsView`: with `EOM_BASIC_WARRIOR_MODELS=1` the humanoid melee types
  `warrior` and `generated_warrior` render as figures A, B, C, E cycled by unit
  id (a string of slot letters, e.g. `E`, cycles only those). The view's own
  clips, locomotion, combat stages, cancel and death drive them; nothing uses the
  demo clock. Other types are unchanged; generated_warrior equipment is not added
  to an overridden unit. Presentation only: no stats, snapshot, server or UI change.
* Leg grounder: stance steps and `hold_state_on_direct_pass` are on only for these
  figures. The second was needed in the game: the view runs direct grounding
  passes (delta < 0) every combat tick for its aim measurement, and those finished
  a stance step and jumped every blend in one frame (knee snaps of 2000+ deg/s at
  attack start). Now only engine frames advance that state.

Verification: `presentation/tests/test_basic_warrior_game_path.gd` (headless,
`--fixed-fps 60`) runs the four figures through the real view on flat and sloped
ground: idle -> attack -> idle three times, attack -> walk, walk -> attack
(melee approach and an attack right after arrival), an attack cancelled
mid-swing followed by a walk. It reads the final pose every frame. `--baseline`
and `--game-models` give the clip-only and the game's own models for comparison.

Limits of this integration: the figures have no Spine02/Spine01, so the view's
slope attack pitch is not applied to them; `strike_endpoint_world` still uses the
game warrior's hand constant (diagnostic only); intended height variation is not
carried (all figures at the game warrior's hip height).

### Try the figures in the game (no provider access)

PowerShell, terminal 1 (local server; the debug flag adds the generated_warrior
unit 5 next to warrior unit 2):

```
cd C:\Users\nicla\development\EmpireOfMinds-basic-warrior\server
$env:EOM_DEBUG_EXTRA_3D_CHARACTERS="1"
py -3.12 -m uvicorn app.main:app --port 8000
```

Terminal 2 (one window controls both players):

```
$env:EOM_CLOUD_CLIENT="1"; $env:EOM_CLOUD_MATCH_KIND="world_map"; $env:EOM_CLOUD_BASE_URL="http://127.0.0.1:8000"; $env:EOM_CLOUD_ONE_PC_DEBUG="1"
$env:EOM_BASIC_WARRIOR_MODELS="1"
& "C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe" --path C:\Users\nicla\development\EmpireOfMinds-basic-warrior\game
```

With `1` the melee units show C (unit 2), A (unit 4, player 1) and B (unit 5);
`E` shows E on all of them. Walk a unit, or bring the two players' warriors
together and attack, to see walk, attack, hit and death on the real path.
