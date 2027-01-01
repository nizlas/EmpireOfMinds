## 2026-08-25 — A2.9b: policy-owned grip dispatch + unit fixture out of the generic core

- **Decision:** close the two ownership gaps A2.9 left. (1) `grip_interaction_profile.gd` becomes a policy **REGISTRY** with no grip mechanism of its own (id → policy script, reserved-id table with a `requires_secondary` declaration, optional injected `policies` override); the socket mapping (`KAPPA_DEG` 12°, `VOLAR_OFFSET_RADII` 1.2, `DISTAL_SHIFT_HAND` 0.15), the hard anatomical preconditions and the semantic acceptance contract move verbatim into `power_grip_1h_policy.gd`, which the assembler resolves and calls. A future interaction profile is therefore a new sibling file (or an injected entry) exposing `POLICY_ID` / `REQUIRES_SECONDARY` / `build_grip_socket_world` / `evaluate_grip_invariants` — never an edit to the registry, the solver flow or the assembler. Reserved ids (two-hand support, shield, bow hold/draw, sling, firearm trigger/support) resolve to no policy and fail closed. (2) `uthana_warrior_hand_fixture.gd` moves out of `game/presentation/equipment/` to live with its asset under `uthana_a2/`, and stops preloading `mixamo_52_hand_family.gd` — it records `EXPECTED_FAMILY_ID` as data while the composition root selects the family. The generic core cannot reach a unit fixture even by path.
- **Proof:** `slice a2` 1339 checks green (was 1281). New structural checks: the core directory contains no unit/asset-specific file and the old fixture path no longer resolves; the registry source contains none of the socket constants or invariant functions; an injected policy id resolves without editing the registry while an unknown id fails closed; the fixture is under `res://assets/.../generated_warrior/` and does not preload a family. New synthetic-unit test injects a fully fabricated fixture (own triangle IDs/normals/UVs, no delegation to the Uthana fixture) plus a procedurally built cylinder weapon into the unmodified core: the core consumes the synthetic identities, never falls back to the Uthana fixture or the demo club, and rejects fabricated patch evidence with classified `GRIP_PATCH_BIND_FAILED` / `GRIP_GEOMETRY_FAILED` rather than a silent pass. Right A2.7 metrics re-measured through the live generic path are unchanged within the pinned tolerances (`dot(D,A)` 0.97815, volar 1.20000r, contact 119.63/135.68/151.01/152.95°, thumb winding +85.74° opposite the fingers' −72.59°, `TOWARD_INDEX`, `nail_out_geom` 0.9337, `pad_in_geom` 0.3033, `closest_patch = pad`); deltas are ≤3e-6 absolute, orders of magnitude inside the parity tolerances, so no recalibration occurred.
- **Boundary:** no gate removed, weakened or re-thresholded; no pose recalibration; left stays DERIVED BUT FULL ASSEMBLE NOT ACCEPTED on the classified T2 contour and is verified still to fail-close after the move (the ownership change does not mask the diagnosis); **bilateral runtime is NOT established**; no fixture compiler, so unit onboarding remains non-automatic; no shield/2h-IK/bow/sling/firearm policy implemented; A1, source GLBs, club geometry and gameplay untouched. This slice is development calibration of the generic production code — future runtime production is intended to be automatic without per-unit human approval.

## 2026-08-24 — A2.9: generic power-grip ownership inversion + accepted-preview migration

- **Decision:** invert the ownership left open by A2.8/A2.8b. The power-grip engine moved MECHANICALLY (no math rewrite, no pose/threshold/socket changes) from `uthana_a2_power_grip.gd` into `game/presentation/equipment/power_grip_1h_engine.gd`; CPU skinning/pad sampling/height into `skinned_mesh_geometry.gd`; melee_1h normalize + grip shape into `melee_1h_normalize.gd` / `melee_grip_shape.gd`. The A2 scripts remain as thin compatibility shells (asset constants + legacy right-hand fallback seams) so the accepted A2.7 legacy path stays byte-equivalent as a parity/diagnostic fixture. `HumanoidHandProfile` and `EquipmentAssembler` take family/fixture/skinning/weapon/engine by INJECTION with named fail-closed errors; `uthana_a2_equipment_composition.gd` is the only place choosing the Uthana concretes. Structural tests forbid `uthana_a1`/`uthana_a2`/asset/preview/club references in the nine core files (script source, not just asset extensions).
- **Proof:** side-by-side parity harness (`test_uthana_a2_power_grip_parity.gd`, 773 checks) runs the OLD accepted path live as the reference against the generic path on the same skeleton/time/radius/fixture: 4 Walking times × 3 grip radii with the deformed surface-ground-truth gate at ALL 12 points, tight float tolerances (5e-4 dots, 0.1°, 2e-3 r — never the acceptance bands), plus 137° global-yaw invariance, determinism (same pose stamp on re-apply) and reversibility. A synthetic stub family/fixture assembles green with injected identities (architecture-only, not multi-unit validation). The F6 walking preview now runs `EquipmentAssembler` (runtime-ownership witness asserted in the runtime test; legacy attachment node must be absent); HUD/keys/views preserved.
- **Boundary:** no recalibration (tau −60, sockets, gates untouched); left stays DERIVED BUT FULL ASSEMBLE NOT ACCEPTED (classified T2 contour); no fixture compiler; no shield/2h-IK/bow/sling/firearm; A1, source GLBs and club geometry untouched (hashes verified). Production Meshy club remains a separate slice.

## 2026-08-24 — A2.8b: hand-surface knowledge preservation after A2.8

- **Decision:** treat A2.8 as a **partial architecture promotion**, not a completed bilateral runtime proof. `docs/EQUIPMENT_INTERACTION.md` stays the single domain owner and now carries the canonical hand-surface ground-truth contract (lessons from A2.1–A2.7). The generic modules are the intended architecture owner but **not** the exclusive accepted runtime until a later migration slice proves A2.7 parity through the assembler and removes A2 preloads. The left T2 / `thumb_middle_penetration_excess` fail-closed result is an explicit next-slice blocker — gates are not weakened to obtain a bilateral PASS.
- **Evidence ownership:** this warrior’s versioned compiled patches, rejected A2.6 `tau ≈ -90°` vs accepted A2.7 `tau ≈ -60°`, rest-winding and bind-sanity live in `uthana_warrior_hand_fixture.gd`. Generic `HumanoidHandProfile` requires an injected fixture and fail-closes without one. Forensic A2 audits remain historical; their measurements are not rewritten.
- **Boundary:** knowledge-preservation only. No left-grip recalibration, no walking-preview migration, no secondary IK, no new interaction profile.

## 2026-08-23 — A2.8: reusable bilateral hand–equipment pipeline

- **Decision:** promote the accepted A2.7 right-hand `melee_1h` experiment into reusable presentation owners — `HumanoidHandProfile`, `EquipmentGripGeometry`, `GripInteractionProfile` (`power_grip_1h_v1`), `HandGripSolver`, `EquipmentAssembler` — without a second gameplay core or a competing equipment doc. Left support is anatomically derived (radial = that hand’s index side; volar from thumb + skinned flesh; right-handed triad completed as `across = L × V`). A rigid weapon has one transform owner. Validation stays on achieved skinned geometry. `docs/EQUIPMENT_INTERACTION.md` became the canonical domain contract (no longer a pending proposal).
- **Boundary:** Mixamo-52 family + this Uthana warrior’s compiled fixture + cylindrical melee handles. Production Meshy-club (`one_handed_palm_frame.gd` det −1) stays a separate slice. Secondary-hand IK, shield/bow/sling/firearm policies, A1 locomotion, source GLBs, and gameplay combat are untouched. Batch multi-unit robustness is a later gate.
- **Proof (partial):** right-hand A2.7 assembler parity (`dot(D,A) ≈ 0.9781`, volar `1.2r`) and existing A2 tests remain the acceptance path. Left frames/socket/winding/nail-pad orientation run through the same API. Full left assemble on this asset fail-closes on classified T2 contour vs distal station. The accepted walking preview was **not** migrated. **Corrected 2026-08-24 (A2.8b):** do not read this entry as a completed bilateral runtime proof.

## 2026-08-22 — A2 grip correction: hybrid canonical power-grip pose + invariant-gated frame

- **Decision:** after two visually failed grip generations, the A2 theoretical audit (`uthana_a2/A2_GRIP_THEORETICAL_AUDIT.md`) identified the primary defect as the weapon→hand frame mapping (shaft on the palm longitudinal axis, det −1 palm basis, mis-identified volar side), not the finger solver. Implemented the audit's recommended **hybrid**: volar-verified right-handed hand grip frame + canonical power-grip socket mapping (`D = normalize(A + tan(12°)·L)`, explicit `melee_1h` `head_side = radial` profile convention, volar axis offset) + authored canonical `power_grip_v1` pose with bounded (±15°, backtracking, classified-fallback) radius refinement — never free CCD. Hard anatomical invariants gate the achieved socket fail-closed BEFORE finger solving; contact gates run on achieved contacts with encirclement ≥ 180° and thumb opposition — scalar distance decrease alone is never a PASS criterion. Superseded `uthana_a2_cylindrical_grip.gd` and `uthana_a2_contact_grip.gd` deleted.
- **Steering proposal:** the reusable weapon-interaction contract was first written to `docs/EQUIPMENT_INTERACTION.md` as a **PROPOSAL**. **Superseded 2026-08-23 (A2.8) / clarified 2026-08-24 (A2.8b):** that doc is the canonical owner of the reusable contracts; A2.8 did not finish bilateral runtime acceptance or walking-preview migration.
- **Boundary:** isolated `uthana_a2/*` only; the production Meshy club path (`one_handed_palm_frame.gd` det −1 defect + the production test's "grip→head along palm +Y" assertion) keeps the old convention and is a separate proposed slice; carry overlay / shield / A1 untouched.
- **Visual gate: PENDING** — user F6 grip inspection (palm/dorsal/thumb/fingertip views) required; automated gates must not be read as visual success.

## 2026-08-09 — N8c: authoritative production processing + deterministic spawn

- **Decision:** implement **N8c** on `origin/main`: additive snapshot-v3 `next_unit_id`; world `end_turn` atomically ticks ending-player production via the ONE canonical `city_production_rules` loop + `FLAT_PRODUCTION_PER_CITY`, advances the turn / clears `has_attacked`, then delivers for the player who has just become current with WorldMap placement (city tile if unit-unoccupied, else first unit-unoccupied smooth-adjacent tile in `DIRECTIONS` order; defer with retained progress when no tile; id / clear / `unit_produced` only after successful placement). Locked event order `production_progress* → end_turn → unit_produced*`; POST primary `event`/`index` stay on `end_turn`.
- **Boundary:** no second tick/delivery algorithm; legal-action shapes unchanged; no client production/placement rules; no presentation/asset/terrain changes; `docs/CITIES.md` narrowly updated (PR #13 also touches that file — not imported/rebased here).
- **Manual/two-client runtime gate: PENDING** for Niclas.

## 2026-08-08 — N8a / N8b / N8R gates PASS; N8 stack authorized to merge into `main`

- **Decision (project owner):** final gate results for the reviewed N8 stack:
  - **N8a manual/visual gate: PASS** — Found City works; the Settler disappears; the city is visible and understandable; unit/city interaction looks correct.
  - **N8b manual/visual gate: PASS** — production selection and progress/cost presentation look correct.
  - **N8R architectural review: PASS** at reviewed commit `709810c613d63d93417a1e35093a8212665ef239`.
  - Absence of the old deprecated Scenario/HexMap gameplay menus is **expected and approved** — that obsolete UI must remain disconnected and must not be restored.
  - **N8c is unblocked** by these reviews and may proceed as its own slice; it is **not** implemented by this integration.
- **Integration authorization:** merge PRs #10 (N8a), #11 (N8b), and #12 (N8R + this gate-status documentation) into `main` in that order using GitHub merge commits (create a merge commit), retargeting stacked bases to `main` after each prerequisite lands. Do not squash, rebase, force-push, or push the combined branch directly onto `main`. Do not delete the three source branches in the integration task.
- **Status docs:** [PHASE_PLAN.md](PHASE_PLAN.md), [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md), and [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md) updated to replace contradictory PENDING / “blocked until N8R” language. Historical decision entries below retain their original PENDING wording as history.

## 2026-08-08 — N8R: single-gameplay-core architecture recovery (locked principle)

- **Decision (project owner):** the N track had drifted toward a second, simplified WorldMap rules engine (N8a/N8b founding/production rules re-implemented on snapshot-v3 dicts beside the proven `Scenario`-typed legacy rules). This is corrected and **locked permanently** ([ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md) "One canonical gameplay core"): Empire of Minds has ONE canonical gameplay core; presentation/map/transport/snapshot/persistence **adapters may differ, gameplay rules may not**; every gameplay slice searches for existing mechanics before adding code; mechanics coupled to deprecated state are **extracted** into map-neutral pure modules, never copied; match-kind-specific copies of map-independent gameplay are forbidden; keeping the deprecated `Scenario`/`HexMap` runtime operational is not a requirement; **N8c stays blocked until N8R is reviewed**.
- **Server refactor (corrected 2026-08-08 after architectural review — the first pass only extracted the WorldMap-side rules and left the legacy algorithms as parallel implementations):** the PROVEN legacy algorithms were recovered as the canonical core. `server/app/domain/city_founding_rules.py` owns the ONE founding decision chain (canonical literal reasons; the map-dependent tile facts — on-map, water, existing city, territory ownership — are explicit adapter inputs whose defaults describe the layer-less WorldMap schema, so the locked N8a order is the observable world chain) and the COMPLETE map-independent founding transition (`found_city_transition` → typed immutable `FoundCityTransition`: consumed founder unit id, allocated city id, advanced `next_city_id`, owner, position, canonical name, first-city capital semantic, empty initial project — neither adapter independently decides founder consumption or city-id allocation/advancement; adapters only reshape it: snapshot-v3 city dict vs the rich legacy `City`, whose palace/population storage fields derive from the transition and whose initial territory comes from `initial_owned_tiles_for_city`, a FROZEN legacy `HexMap` territory policy that remains deprecated-path gameplay, never shared WorldMap gameplay). `city_production_rules.py` owns the ONE selection decision chain (the legacy progress-unlock gate is an explicit policy input — `city_project_not_unlocked` between `unknown_city_project` and `project_already_set`; the WorldMap path passes no policy), the canonical `{project_id, progress, cost}` project state with DERIVED completion (`progress >= cost`; the snapshot-v2 `ready` flag is that predicate materialized by the adapter), the proven production tick + delivery loop moved out of the Scenario-coupled `production_rules.py` (eligibility, ascending city-id ordering, sequential unit-id allocation, project clearing, `production_progress`/`unit_produced` engine-event construction; yields and spawn positions are caller-supplied facts), the event progress representation, and `FLAT_PRODUCTION_PER_CITY`. `world_production_rules.py` removed; `world_actions.py`/`world_legal_actions.py` are thin wire/snapshot/WorldMap adapters; the deprecated `actions/found_city.py`, `actions/set_city_production.py`, and `production_rules.py` are Scenario fact adapters over the SAME core (envelope parsing, Scenario fact extraction, snapshot-v2 materialization incl. territory/palace/`project_type`/`ready` storage keys) — **no second founding or production validator, apply, tick, or delivery algorithm remains anywhere**. The legacy validators now return the canonical wire strings directly, so the API's found-city/production reason remaps were deleted as identity maps; external N8a/N8b behavior stays byte-identical on both paths (schemas, literal wire rejection reasons, first-failure ordering, legal-action ordering, snapshot/event shapes, revision/persistence/hash behavior, drift-500 before mutation). Impossible-state defensive branches of the pre-N8R legacy validator (project dict without `project_id`) were dropped; unused dead `stamp_events` removed.
- **Godot refactor (bounded):** N8 city UI extracted from `cloud_world_play.gd` into `world_city_selection_ui.gd` (Found City button) and `world_city_production_panel.gd` (production panel), signal-reporting components; the scene remains composition/wiring and submits only exact served rows; no local founding/production legality.
- **Guards:** `server/tests/test_city_rules_canonical.py` — pure-rule behavior with plain facts (no Scenario/HexMap/WorldMap/transport/persistence), **behavioral parity** (equivalent founding/production facts through the deprecated Scenario adapter and the active snapshot-v3 adapter produce identical decisions and semantically identical transitions — one algorithm, not two agreeing copies), pure-fact tick/delivery coverage incl. N8c readiness (flat yields + v3-shaped project dicts run the same loop with no Scenario), limited single-implementation patch guards (patching the one canonical validator OR the one canonical founding transition changes BOTH state adapters' decisions and apply results, and world legal-actions derivation), and AST dependency walls (canonical rules import no map/transport/persistence; world modules import no deprecated snapshot-v2 gameplay; the Scenario modules must import the canonical rules). `game/cloud/tests/test_world_city_ui_components.gd` — components render exclusively served rows; composition guard; world path never touches the deprecated local `production_tick`/`production_delivery` loop.
- **Caveat:** no gameplay redesign — N8a/N8b manual/visual gates stay PENDING and carry over unchanged; N8c untouched.

## 2026-08-08 — N8b: flat world production base + server-authoritative production selection

- **Decision:** implement **N8b** stacked on pending N8a: establish `world_production_rules.FLAT_PRODUCTION_PER_CITY = 1` (not ticked until N8c); extend city rows with additive `current_project` (`null` or `{"project_id","progress","cost"}`); world `set_city_production` (`schema_version` 2, project ids `produce_unit:warrior` / `produce_unit:settler` / `none`) with locked first-failure order ending at `project_already_set`, registry costs 2/2, **no unlock gating**; legal-actions serve submit-ready production rows in legacy `none`+sorted order; minimal client production UI submits exact served rows and shows snapshot progress/cost only.
- **Boundary:** N8b ends at selectable production projects + the flat yield constant. Production progress / ready / spawn / `next_unit_id` stay **N8c**. No science, food, buildings, yields overlays, AI production, terrain, or N7 animation changes. Alpha-store recreate policy applies to the N8b snapshot shape extension.
- **Manual/visual gate: PENDING** (N8a gate also remains PENDING) — production-choice UI readability / progress-cost updates not approved yet.

## 2026-08-08 — N8a: server-authoritative world city founding

- **Decision:** implement **N8a** on the `world_map` path: world `found_city` (legacy wire shape) atomically validates the acting Settler, allocates `next_city_id`, appends a minimal city row `{"id","owner_id","position","name"}` (N8b later adds `current_project`), consumes the Settler, bumps revision, and appends a legacy-shaped `found_city` event. Initial snapshots carry `cities: []` and `next_city_id: 1`. Locked first-failure order ends at `tile_already_has_city`; cities never block unit movement; no water/territory/elevation/minimum-distance founding rules on schema v1.
- **Client:** `WorldCitiesView` renders snapshot cities at N4 anchors (reused `ancient_village`); Found City submits the exact served row only; shared-tile selection cycles unit↔city; consumed selected settlers clear safely on snapshot apply — never optimistic city create or Settler consume.
- **Boundary:** N8a ends at displayable/selectable authoritative cities. **N8b** owns `set_city_production` / `current_project` / flat yields; production progress and spawn stay **N8c**; science/AI settlement stay out. N7 animation/locomotion/combat presentation (incl. Walking scale `0.445` and lethal-swing aim continuation) untouched.
- **Manual/visual gate: PENDING** — do not mark city marker readability or shared-tile selection feedback passed until Niclas approves.

## 2026-08-07 — N7g.3 correction: authoritative capture after eliminating a defender

- **Decision (project owner, first manual visual test of N7g.3):** World Combat 0.1 tile occupation is **server-authoritative** and permanent: if the defender survives, the attacker remains on its original tile; if the defender is killed and the attacker survives, the attacker **captures and occupies** the defender's former tile in the resulting snapshot; if the attacker is killed by retaliation, it captures nothing and is removed. The client derives the survivor's final presentation destination only from the deferred authoritative response snapshot — never from `defender_killed` alone, and never as a client-only animation.
- **Presentation corrections (same review):** melee approach to a standoff before the first swing; impact-timed overlapping swing/hit (`COMBAT_IMPACT_DELAY_SEC`); every hit plays `Hit_Reaction_1` before `Dead`; multi-point corpse terrain fit; survivor return vs occupation travel. Animations never determine outcomes. `CombatClashBurstView` remains excluded. N7g and the manual/two-client gate stay PENDING until Niclas visually approves the correction.
- **Scope:** smallest server change in `world_actions.apply_attack_unit` (snapshot `position` only; no new wire field); client presentation state machine in `world_units_view.gd`; focused server + Godot tests; canonical docs replace the obsolete “attacker never advances” wording.

## 2026-08-06 — 3D world integration — N7e checkpoint closed: local two-client gate passed, Hetzner gate waived (N7a–N7e complete)

- **Decision (project owner):** close the **N7e** verification checkpoint on the automated coverage audit (all N7 contract points already proven; server `slice n7` 86 passed, Godot `slice n7` 6/6 suites, `smoke` 11/11 — no defect, no new tests) **plus the passed local two-client gate**: one local FastAPI server, two normal front-door Godot clients (`EOM_CLOUD_PROFILE=A/B`), client A creating the `world_map` match through the UI and client B joining through the lobby, with successful movement and End Turn handoff in both clients (Niclas, 2026-08-06). The **Hetzner two-client gate — including reconnect mid-match and the post-build image-content check — is WAIVED BY PROJECT OWNER, NOT RUN** (no deploy refresh performed); remote validation moves to the next deploy refresh instead of blocking N7. **N7a–N7e are complete; the next slice is N7f** (unit locomotion presentation).
- **Procedure correction (locked):** standard two-client testing uses the **normal front door** — `EOM_CLOUD_CLIENT`, `EOM_CLOUD_ONE_PC_DEBUG`, `EOM_CLOUD_MATCH_ID`, and `EOM_CLOUD_SEAT_TOKEN` must be **unset** (a set `EOM_CLOUD_CLIENT` skips the front door and auto-opens the map without a claimed seat — `No seat identity`); `EOM_CLOUD_MATCH_KIND=world_map` on the creating client only makes the front-door Create produce a world match. Recorded in [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md) for both the local and the future remote procedure.
- **Caveat:** docs-only closure — no code, tests, schemas, or content changed; the known non-blocking `cloud_front_door.gd:69` startup warning is deliberately untouched (separate task).

## 2026-08-06 — 3D world integration — N7d one-PC debug mode + gate correction (locked dual-entry applied)

- **Decision:** the N7d manual/visual gate had been incorrectly narrowed to two client instances; it is corrected to the **locked dual-entry direction** (2026-08-04 N3c.6 entry): local testing uses **one local authoritative FastAPI process + ONE Godot instance** that controls both players in turn, through the exact same client-server API/action path as remote play. Genuine two-client verification (two `EOM_CLOUD_PROFILE` instances, local and remote authority, reconnect) stays **N7e**.
- **One-PC debug mode (dev-only, client-only):** explicit `EOM_CLOUD_ONE_PC_DEBUG=1` opt-in, valid only for `world_map` matches against a loopback server (`127.0.0.1`/`localhost`); `EOM_CLOUD_DEBUG` stays logging-only. A fresh env-driven match is driven to ongoing through the **normal staging APIs** (create → adopt the returned host token → claim both seats, whose own returned tokens are the required faction/ready credentials — the host token is deliberately not a seat credential → assign the first two distinct server-advertised civilizations deterministically → ready both seats → fetch the ongoing snapshot with the host token). During play the effective actor **follows the authoritative snapshot's current player**: an accepted End Turn rebinds to the new current actor, clears selection/markers/both served-legality slots, and fetches that actor's fresh summary legality — the next player is immediately controllable in the same window. Host-token authority is used **only** in this mode; responses stay bound to actor/revision/requested mode (previous-actor responses can never render or submit); actions remain exact served rows. Normal seat-token/profile multiplayer is byte-identically unchanged when the flag is absent. No server code, schema, or API changes.
- **Shared session hardening:** `CloudSession` retries **GETs only, once**, on transport-level keep-alive failures (HTTP 0 before the request is sent — observed after the long GDScript terrain solve outlives the server's keep-alive window); POST/PATCH are never retried because a lost-response retry could double-apply an action.
- **Outcome (2026-08-06):** Niclas passed the N7d manual/visual gate in the one-PC debug session: unit movement and End Turn handoff worked for both players in the same Godot window. Instant reposition and unchanged facing are accepted N7d behavior; locomotion/facing remain N7f. The result is recorded in [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md); N7d is done and N7e owns genuine two-client local/remote verification.

## 2026-08-06 — 3D world integration — N7 subdivision recorded + N8 subdivided: plan to the first two-player WorldMap gameplay loop (docs-only)

- **Decision (roadmap):** record the shipped N7 sub-slices and subdivide the remaining road to the first complete two-player `WorldMap` gameplay loop. **N7a** (server world units + `move_unit`/`end_turn`, fail-closed map-identity verification), **N7b** (served world `legal-actions` behind the seat-token gate), and **N7c** (client unit rendering at the N4 anchors) are **done (2026-08)** — [PHASE_PLAN.md](PHASE_PLAN.md) now carries them as done rows (the old single “N7 — Planned” row and “not started” status were stale). Remaining plan: **N7d** client world interaction loop (selection, served destination markers, action submission, End Turn, snapshot polling, turn/status UI — client-only); **N7e** N7 verification checkpoint; **N7f** unit locomotion presentation (walking animation, facing, slope alignment, foot grounding — presentation-only, gates nothing); **N7g** world Combat 0.1; **N8a** minimal world cities + `found_city`; **N8b** flat yields v2 + production selection; **N8c** authoritative production processing + deterministic spawn (**hard prerequisite: N7g** — produced units carry `current_hp`/`has_attacked`); **N8d** two-player loop checkpoint. Full per-slice contracts: PHASE_PLAN “Planned N7d–N8d”.
- **N7g placement validated:** combat stays in the **N7 unit-action family** (depends only on units/adjacency/edges; N8 stays purely economic — yields/cities/production). The earlier single forward reference that bundled “movement/facing presentation” into N7d is reconciled: interaction closes in N7d, locomotion polish is N7f.
- **Boundaries reaffirmed:** server authority + served legality only; deterministic snapshots/`state_hash`/events; canonical content **schema v1 untouched** (no water/terrain-category/passability expansion); snapshot v3 evolves additively; flat initial yields, deliberately minimal city/production rules; no new terrain/camera/asset work; no new legacy-path compatibility investment; **N9 unchanged** (full cutover + legacy removal); world-match creation stays env-opt-in through N8.
- **Locked (Niclas review, 2026-08-06):** **N7g** — attack gating via additive `has_attacked` (an attacking unit can neither move nor attack again until its owner's next turn; pre-attack movement stays budget-free), melee requires a traversable smooth edge (cliff/missing edge blocks fail-closed), and Combat 0.1 is **warrior-vs-warrior only** — warrior-vs-settler is explicitly outside N7g (a future rule would be its own approved slice, not an open question). **Alpha store (generalized):** required world snapshot-shape expansions through N8c are not migrated — affected existing `world_map` matches are recreated after deployment (every shape-extending slice, not only pre-N7g). **N8c delivery (legacy-equivalent):** production tick for the ending player before turn advance → turn advance → delivery for the player who has just become current (a produced unit becomes available when its owner gains control and cannot be attacked during the intervening opponent turn); `progress >= cost` = completed/ready and completed projects stop accruing; deterministic placement on becoming current (producer city tile if unit-unoccupied, else first unit-unoccupied smooth-adjacent in `DIRECTIONS` order), no placement → completed project + progress retained and retried; `next_unit_id` allocated, `unit_produced` emitted, and `current_project` cleared only after successful placement; ready cities in ascending city-id order with occupancy updated after every spawn; event order `production_progress`* → `end_turn` → `unit_produced`* with the POST response `event`/`index` staying the accepted `end_turn`. **Id counters:** additive `next_city_id` (N8a) / `next_unit_id` (N8c). **N7d served-legality freshness:** legal-actions results valid only for their returned revision + still-current selection; stale async responses discarded; newer snapshots clear markers and refetch while the selection remains valid; never submit a served row whose legal-actions revision differs from the held snapshot revision (headless-verified). Manual gates added: N8b production-choice UI readability + progress/cost updates; N8a expanded to include shared-tile selection feedback.
- **Locked (Niclas review, 2026-08-06 — second pass; no gameplay contract remains proposed):** **N8a city placement/passability** — cities do not block unit movement, N8 has no minimum city distance, and after the standard action/unit/map validation an existing city on the founding tile is the **only** city-placement restriction. **N8a shared-tile selection** — a tile with one selectable object selects it directly; when a selectable unit and a city share the tile the first pick selects the unit and repeated picks on the unchanged tile alternate deterministically between city and unit; changing tile or clearing selection resets the cycle; visible feedback must always identify the selected object clearly. **N8b gating** — both `produce_unit:warrior` and `produce_unit:settler` are always selectable; no unlock gating, world science, or `progress_state` on the `WorldMap` path in N8. **N8b values** — flat production **1 per city on each accepted owner `end_turn`**; registry costs stay 2 (Warrior) / 2 (Settler); recorded explicitly as balance placeholders, not final balance. Everything else reuses existing canonical contracts (Local Combat 0.1 math verbatim, legacy wire shapes, `CityProjectDefinitions`, city naming, legacy event names).
- **Caveat:** docs-only slice — no code, tests, schemas, or content changed; stale N7a–c/N7d wording reconciled across [PHASE_PLAN.md](PHASE_PLAN.md), [MAP_MODEL.md](MAP_MODEL.md), [CLOUD_PLAY.md](CLOUD_PLAY.md), [UNITS.md](UNITS.md), [ACTIONS.md](ACTIONS.md), [MOVEMENT_RULES.md](MOVEMENT_RULES.md), [CITIES.md](CITIES.md), [CLOUD_API_V0.md](CLOUD_API_V0.md), [CURRENT_ARCHITECTURE.md](CURRENT_ARCHITECTURE.md).

## 2026-08-05 — 3D world integration — N6 snapshot v3 + server-fed client world bootstrap (opt-in world_map match kind)

- **Decision:** implement N6 as an **opt-in `match_kind: "world_map"`** beside the untouched legacy path. `POST /v1/matches` with `match_kind: "world_map"` (optional `map_id`, default `handdrawn_test_map_full_01`; unknown kind/map → 400) creates a match whose **snapshot v3** carries only `MapIdentity.to_dict()` (`map`), `revision`, and `turn_state` (`player_factions` after auto-start) — **no embedded tiles, edges, terrain, or geometry** (`server/app/domain/world_match.py`). `MapIdentity.to_dict()` has exact key/value parity between `server/app/domain/world_map.py` and `game/domain/world/map_identity.gd`.
- **Legacy preserved:** absent `match_kind` remains the legacy path byte-for-byte — create body, snapshot v2, meta, and lobby rows unchanged; `match_kind`/`map_id` are **absent (not null)** everywhere for legacy matches. Default entry unchanged until N9.
- **Client bootstrap (strict, no fallback):** `game/cloud/world_snapshot_bootstrap.gd` parses snapshot v3, loads canonical content by `map_id` via a new manifest lookup (`MapContentLoader.load_world_map_by_id`), and verifies schema version + raw-byte `content_hash` against the server identity; missing content or any mismatch **fails visibly and explicitly**. The production scene `game/cloud/world_play/cloud_world_play.tscn` builds the shared `TerrainWorld` + N4 anchor UI from the verified `WorldMap`. Terrain solving/geometry stay Godot-only; the server ships only the identity.
- **Routing:** `BootIntent.match_kind` + `play_scene_for_match_kind` route every gameplay entry — legacy → `main.tscn`, `world_map` → `cloud_world_play.tscn` — preserved across all five client transitions (env-create via `EOM_CLOUD_MATCH_KIND`/`EOM_CLOUD_MAP_ID`, create response into staging, lobby join, saved-match resume, staging poll into gameplay). `cloud_session.gd` gains optional create parameters without changing the legacy request body.
- **Gameplay guard:** `POST .../actions` and `GET .../legal-actions` return an explicit **409** for `world_map` matches immediately after snapshot load (after the 404 check, before credential/status/action processing) — server-authoritative gameplay on world matches is N7.
- **Scope:** no units, movement, actions, yields, cities, client-side legality, default-entry cutover, or legacy removal. Verified via new `n6` server/Godot test slices, full-suite regression runs (pre-existing failures on `main` re-confirmed, no new ones), cross-language identity checks, and a local uvicorn end-to-end flow (create/staging/lobby/resume + real client world rendering for env-create and resume).

## 2026-08-04 — 3D world integration — N5 server WorldMap foundation + derived-copy content packaging with git-attribute hash lock

- **Decision:** implement N5 with a **committed byte-identical derived content copy under `server/content/maps/`** (plus its own `manifest.json`), maintained by the existing sync tool (`tools/content/sync_map_content.py` now writes/checks **both** the Godot and server destinations) and copied into the image by `server/Dockerfile` (`COPY content/` → `/app/content/maps`). The Docker build context stays `server/`. **Rejected alternative:** widening the compose build context to the repo root — touches deployment structure and [DEPLOY_HETZNER.md](DEPLOY_HETZNER.md) for no benefit over the established derived-copy pattern.
- **Hash-stability lock:** a new repo-root `.gitattributes` marks canonical and derived map JSON + manifests `-text` so git never rewrites line endings and the raw-byte SHA-256 `content_hash` stays stable across checkout, sync, and image build; proven by `git check-attr text` (`text: unset`) plus raw-byte/hash assertions in `server/tests/test_map_content_packaging.py`.
- **Loader contract:** `server/app/domain/map_content_loader.py` — `EMPIRE_MAP_CONTENT_DIR` is **authoritative when set** (invalid override → `InvalidContentRootError`, never a fallback); discovery rejects duplicate `logical_map.id` (`DuplicateMapIdError`) and origin/folder mismatch; invalid UTF-8 → `InvalidMapContentError`; `edge_overrides` empty-only. The loader computes `MapIdentity` and never compares it against an expected identity (identity comparison = N6 Godot bootstrap). The sync tool's structural acceptance of non-empty `edge_overrides` was tightened to the same empty-only rule (validator divergence closed).
- **Parity:** Python `WorldMap` (`server/app/domain/world_map.py`, separate from frozen legacy `HexMap`) reproduces every Godot golden (reference hash `16cc82c3…d8c6`, 168 tiles, 452 edges = 78 cliff + 374 smooth, bounds/base/step) plus a new shared canonical **edge-stream digest** `b3f613b49ef518cd4ee229ac7e89c12560e145cb235916dbc7d301e6d040cb7f` pinned in both `server/tests/test_world_map_loader.py` and `game/domain/tests/test_world_map_foundation.gd` (test-only Godot addition).
- **Boundaries preserved:** terrain solving and geometry generation stay Godot-only; the server holds tiles/elevations/edges. Legacy `HexMap`, snapshot v2, API, and match behavior untouched; the server `WorldMap` is not wired into matches (N6).
- **Scope:** N5 only — no match kind, snapshot v3, bootstrap, units, movement, yields, or cities.

## 2026-08-04 — 3D world integration — N5–N9 roadmap reordering (server WorldMap before authoritative movement)

- **Decision:** reorder the remaining N track so the server-side foundation lands before gameplay: **N5** server logical `WorldMap` foundation (Python `WorldMap` + server-owned canonical content loader + explicit server content packaging with hash stability); **N6** snapshot v3 (`MapIdentity` + mutable state, no embedded tiles/edges) + server-fed client world bootstrap; **N7** server-authoritative units, movement, and actions; **N8** yields v2 + minimal cities (flat base yields on schema v1 — no content-schema expansion pre-approved); **N9** full cutover + legacy removal (default-entry/`BootIntent` cutover, snapshot v2 retirement, legacy match-creation removal, Python + GDScript `HexMap` removal, category-dependent rule removal/migration, 2D renderer removal). Old N7's foundation work dissolves into N5/N6; its residual cutover work merges into N9.
- **Why:** the locked dual-entry direction makes all gameplay server-authoritative (one-PC play differs from cloud by address only), yet the server has no `WorldMap`, no canonical content loading, and snapshot v2 embeds legacy `HexMap` cells. Units/movement before the server `WorldMap` and snapshot v3 bootstrap would require either client-owned movement legality (violating the authority charter) or a throwaway debug-only rules core immediately rewritten by the server migration. Server `WorldMap` and the snapshot/bootstrap path must therefore precede authoritative movement.
- **Boundaries preserved:** TS-08 solving and geometry stay Godot-only — the server holds tiles/elevations/edges, never geometry. Completed N1–N4 contracts are unchanged. Earlier decision-log entries keep their historical slice numbering (their N5–N8 references describe the pre-reordering roadmap).
- **Scope:** documentation + implementation-skill renumbering only. No production code, tests, fixtures, or content changed.

## 2026-08-04 — Terrain — N3c.7 visual approval (interim daytime environment), N3 terrain construction closed

- **N3c.7 visually approved as an interim daytime environment:** the shared production lighting rig (`game/presentation/world/terrain_lighting.gd`, built by `TerrainWorld` for every entry — dev harness, dev preview, future server-fed gameplay) is accepted. Approved state: the restored **accepted gameplay lighting unchanged** (key sun `rotation (-50°, -32.5°, 0°)` energy 1.55 with PSSM 4 blended-split shadows; opposing shadowless fill `rotation (-38°, 147.5°, 0°)` energy 0.45; flat non-sky ambient; Filmic tonemap), plus the blue upper sky, the **mathematically seamless shared horizon color** on both hemispheres, and the broad fade to the subdued dark lower backdrop.
- **The procedural sky is intentionally provisional:** an interim daytime placeholder that replaces the cave-like dark-grey backdrop — **not** a final art-direction lock. **Final sky art direction, clouds, and richer atmosphere are deferred to a later dedicated slice.** The decorative sky disc may sit outside normal framing; the gameplay light is never moved for it.
- **N3 closed:** with N3c.7 accepted, the N3 terrain-construction slice (N3a topology, N3b height solve + native backend, N3c.1–N3c.7 geometry/preview/materials/collision/picking/runtime world/lighting) is complete. Next planned work: **N4** (world anchors + projected screen-space UI).
- **Scope:** approval + documentation closure. No clouds/fog/weather/time-of-day, no N4 work, no server transfer, no legacy removal.

## 2026-08-04 — 3D world integration — shared runtime terrain world + locked dual-entry direction (N3c.6)

- **Decision:** Lock the **shared runtime-world plus dual-entry direction**. `game/presentation/world/terrain_world.gd` is the **single reusable production-side assembly** of the accepted N3 terrain chain (caller-supplied authoritative `WorldMap` → lattice → solved surface → rendered top/walls with the accepted materials → derived collision → orbit camera → tile/cliff picking). There must never be a second terrain implementation: the dev inspection preview and every future entry wrap this component.
- **Dual entry (locked):** **remote multiplayer** runs against the **remote authoritative server**; the future **one-PC debug mode** runs against a **locally running authoritative server**. Both use the **same client-server API/action path** (actions, validation, authoritative rule path) and both feed this same runtime-world scene an already constructed `WorldMap`; the player may later control both players from one computer. The runtime world never loads maps itself, never constructs gameplay state, has no legacy `HexMap` dependency, and never chooses the solver backend (caller-supplied; the dev preview and the dev harness own their own Auto policies — automatic production backend selection stays deliberately deferred).
- **Dev terrain runtime harness (not a gameplay route):** `game/dev/terrain_runtime_harness/terrain_runtime_harness.tscn` is a development-only visual/runtime integration harness — it loads `handdrawn_test_map_full_01` directly (allowed only because it is a dev harness) and displays the runtime world. It is explicitly **not** the future one-PC debug mode (that mode goes through the local authoritative server per the dual-entry lock). Picking is exposed as presentation output (`terrain_picked` signal + `last_pick`) for later N4 selection/overlays.
- **Unchanged:** implementation of the server-fed `WorldMap` path remains N7 (snapshot v3); the cloud front door remains the project main scene; the legacy playable path is untouched.
- **Scope:** N3c.6 implementation + documentation. No N4 anchors/UI, no N5 units/movement, no N7 server schema work, no production lighting, no N8 legacy removal.

## 2026-08-02 — Terrain — N3b visual approval, native cg_plain backend (N3b.1b), derived-cache contract

- **N3b visually approved:** the solver-generated reference-map surface rendered by `game/dev/terrain_preview/` is accepted; N3b status is Done without qualifiers.
- **Native backend ownership (N3b.1b):** `Ts08HeightSolver` (GDScript) remains the verified reference implementation and clean-checkout default. The `EomTerrainNative` GDExtension ports **only** the rank-3/plain-PCG hot path with unchanged mathematics (normalized umbrella `L`, `B = LᵀL`, hard-pin elimination, Jacobi diagonal, planar warm start, rel tol `1e-8`, max 40000 iterations, deterministic accumulation order; one GDScript/C++ crossing per solve). Component census/routing and the analytic/deflated routes stay GDScript on every backend. The native path is **explicit opt-in** and fails loudly when the locally built DLL is absent — no silent fallback, no committed binaries. Measured on the reference map: bit-identical heights, same 1526 iterations, 653 ms vs 56.1 s GDScript (85.8×). Automatic production backend selection is deliberately deferred.
- **Derived terrain cache contract (approved, recorded in [MAP_MODEL.md](MAP_MODEL.md); format not designed):** fixed maps may ship prebuilt derived caches; future procedural maps generate on cache miss; an exactly identical previously generated map may reuse its cache; cache identity = actual `WorldMap` content hash + generator/parameter/format versions; `WorldMap` stays authoritative and caches remain regenerable derived data.
- **Scope:** N3b.1b implementation + documentation. No cache implementation, no N3c/mesh, no GPU/SIMD/multithreading, no preconditioner changes.

## 2026-08-02 — 3D world integration — terrain production path vs N2 derived golden (N2 docs alignment)

- **Decision:** Lock the terrain **authority hierarchy** for the fixed-grid Godot 3D parity milestone:
  1. **Authoritative terrain input** — canonical 2D logical map + integer height-level grid in `content/maps/` → **`WorldMap`** (N1). Sole source input for terrain construction.
  2. **Production path** — continuous 3D terrain is **generated** by running a **TS-08-equivalent solver** on that input (target Godot runtime pipeline; future server-side where applicable). The solver is part of construction — **not replaced** by a pre-solved export.
  3. **N2 reference dataset** — `content/terrain/reference/handdrawn_test_map_full_01_ts08_stage2_reference_v1.json` is a **derived reference golden** exported from the accepted Blender TS-08 Stage-0/2 chain for parity testing and audit. It is **not** the final production terrain source.
  4. **Optional N3 checkpoint** — loading the pre-solved N2 dataset for an early visible 3D world is permitted as a **temporary visual-parity checkpoint only** — **not target architecture**.
  5. **Never authoritative** — mesh, collision, sampled surface heights, N2 JSON, `.blend` artifacts (presentation derivatives only).
- **Supersedes (partial, preserves history):** the **2026-08-02 N0** bullet that first visible terrain is the “TS-08 **dataset surface**” as the production path; the **2026-08-01 TS-08 adoption** entry’s “reference dataset” in the parity contract is retained but clarified — the dataset is a **golden for comparison**, not the runtime terrain source. Algorithm/parameters in [TERRAIN_SURFACE_TARGET.md](TERRAIN_SURFACE_TARGET.md) and canonical 2D input remain authoritative for *what* to build; N2 golden is authoritative for *whether the built solver matches* the accepted TS-08 result on the reference map.
- **Unchanged:** TS-08 solver code/parameters/goldens; N2 export/audit implementation; no interim stepped-hex fake terrain; mesh never becomes gameplay authority; Blender development-only.
- **Scope:** documentation and steering alignment only (N2 boundary). Updated governing docs and constrained-implementer skill; no Godot/server/gameplay code.

## 2026-08-02 — 3D world integration — clean-foundation map architecture (N0 docs)

- **Decision:** Build the 3D world on **clean foundations**. One new canonical logical map authority — **`WorldMap`** — from slice **N1** onward. The current GDScript and Python **`HexMap`** implementations are **legacy**: frozen (no adapters, no new functionality), may break during migration, and are scheduled for removal in slice **N8**.
- **No parallel authorities:** do not create parallel `WorldMap` and `HexMap` authorities; do not introduce an adapter solely to keep the deprecated 2D map working; do not postpone unification.
- **Legacy may break:** categorical `terrain` / `landform` / `woods`, category-based yield tables, snapshot v2 cells, the 2D map renderer, and rules/presentation coupled to that model may be rewritten, replaced, broken, or removed. Reuse existing code only where it fits the new model cleanly — not for backward compatibility.
- **Preserved concepts:** canonical axial tile identity, deterministic coordinate conversion, server-authoritative multiplayer, separation of state and presentation, explicit actions, stable tile ids for entities, deterministic content identity.
- **Scope:** documentation only (N0). No code, no JSON payload changes, no `WorldMap` implementation.

## 2026-08-02 — 3D world integration — coordinate contract, terrain, picking, identity (N0 docs)

- **Coordinate contract:** [WORLD_COORDINATES.md](WORLD_COORDINATES.md) — stored `(q, r)` are orientation-neutral; pointy-top and geographic directions belong to the **Godot world embedding** (`+X` east, `−Z` north, `+Y` up, `S = 1.0`, axial `(0,0)` at world origin in X/Z). Camera orientation is independent of logical map orientation. Import boundary for the reference payload: **identity** value transform; legacy drawing used a different flat-top image embedding. Blender→Godot axis conversion `(x_g, y_g, z_g) = (x_b, z_b, −y_b)` at dataset export only; Blender-internal baseline coordinates must not leak into runtime gameplay.
- **No interim fake terrain:** no stepped-hex renderer from separate flat plates. N1 ends with a tested non-rendered foundation. **Superseded (2026-08-02, N2 terrain-direction alignment — see entry below):** the earlier wording that “first visible terrain is the real continuous TS-08 **dataset surface** (N3 after N2 export)” treated the N2 pre-solved export as the production path. **Current direction:** production terrain is **solver-generated** from the canonical 2D map; the N2 dataset is a **derived golden** for parity/audit only; an optional N3 checkpoint may load that pre-solved file temporarily for visual parity — not target architecture. TS-08 solver not redesigned.
- **Cliff picking:** cliff-face raycast hits resolve primarily to **`edge_id`** and adjacent tile identities with cliff-vs-top classification. **No** universal rule that cliff hits always select the lower tile — tile-requiring operations define their own policy, ask for top-surface targeting, or choose explicitly. Gameplay legality from authoritative edge data, never visual triangles alone.
- **MapIdentity:** canonical immutable content identified by `map_id` + `schema_version` + deterministic `content_hash` (raw file bytes). Snapshot **v3** (N7) carries `MapIdentity` plus mutable match state; does **not** repeat every immutable tile/edge. Client and server load matching content and verify hash; mismatch fails explicitly.
- **Public vs secret:** client public map package contains shared observable physical terrain only. Hidden geology, undiscovered deposits, and unrevealed resources are server-owned and must not ship in the public package. Player-scoped knowledge is not shared physical truth; undiscovered knowledge is not rendered as shared 3D objects.
- **Payload hygiene (deferred):** reference payload has `elevation_step: 0.4`, no explicit `elevation_base` (effective base 1 from parser default). Adding `"elevation_base": 1` is approved future hygiene with TS-08 re-validation. Preserve `"orientation": "pointy_top_custom_axes"` as historical label — do **not** rename to `axial_v1` (not an orientation name); future schema may add `coordinate_convention`.
- **Yield direction:** retire category-based intrinsic yield tables for the new model. v1 uses simple flat physical base yields with extension points for capabilities, knowledge, improvements, and physical properties. `Hill` is normally derived, not primitive; cliff is an edge relation.

## 2026-08-01 — Map content — extract TS-08 reference map to content/maps/ (Slice B+C)

- **Decision:** Extract the embedded `TERRAIN_MAP_JSON` payload into **`content/maps/reference/handdrawn_test_map_full_01.json`** (JSON envelope schema v1). Blender tooling loads the canonical file via **`tools/blender/terrain/eom_map_content.py`**; `generate_terrain_terrainmap_handdrawn_full_01.py` preserves the `TERRAIN_MAP_JSON` module attribute for existing consumers.
- **Validation:** parsed-value equality with the pre-extraction embedded payload; TS-08 Stage 0–3a audit reports regenerated and compared against accepted pre-change reports.
- **Deferred unchanged:** Godot loading, coordinate translation, elevation integration, export packaging (Slice D).
- **Scope:** canonical JSON file, bpy-free loader, Blender consumer migration, documentation alignment, accepted regression artifacts. No Godot/server/gameplay changes.

## 2026-08-01 — Map content — approve repo-root content/maps/ architecture and JSON envelope schema v1 (docs-only, Slice A)

- **Decision:** Logical map source content lives at repo-root **`content/maps/`** with three categories: **`reference/`** (parity/regression/audit maps), **`authored/`** (intentionally designed playable maps), **`generated/`** (curated generator results deliberately promoted into version control). Ordinary runtime-generated maps belong in **future user save/cache data**, not under `content/maps/`.
- **Schema v1:** JSON envelope with `schema_version`, `origin`, `provenance`, and `logical_map` (the existing TerrainMap IR unchanged). **`logical_map.id`** is the canonical map identity; no duplicate envelope-level `map_id` or `display_name` in v1. Reserved for future use: `generator_id`, `seed`, promotion status — not added until a concrete consumer exists.
- **Rules:** folder placement is not the only semantic indicator; all map origins must produce the same authoritative logical map representation; generator algorithms belong in code; logical map is authoritative, Blender/Godot terrain outputs are deterministic derivatives.
- **First reference file (planned, not yet created):** `content/maps/reference/handdrawn_test_map_full_01.json` — the current TS-08 hand-authored grid, currently embedded as `TERRAIN_MAP_JSON` in Blender tooling.
- **Deferred:** Godot loading, coordinate translation, elevation integration, export packaging (Slice D); promotion admin workflow design; save-game map serialization.
- **Scope:** documentation only ([MAP_CONTENT.md](MAP_CONTENT.md) created; cross-links in MAP_MODEL.md, CURRENT_ARCHITECTURE.md, constrained-implementer skill). No extraction, no code changes.

## 2026-08-01 — Terrain — adopt TS-08 as canonical model; approve fixed-grid Godot 3D terrain parity direction (docs-only)

- **Decision:** The **TS-08 cut-domain thin-plate model** ([TERRAIN_SURFACE_TARGET.md](TERRAIN_SURFACE_TARGET.md)) is the **canonical terrain model**, and its accepted Blender chain (Stage 0 cut-lattice topology audit, Stage 1 no-cut thin-plate CG, Stage 2 cut-domain thin-plate CG, Stage 3a basic cliff walls + stone wall material) is the **approved reference implementation**. The **approved next terrain milestone** is **Fixed-grid Godot 3D terrain parity** ([PHASE_PLAN.md](PHASE_PLAN.md)): Godot-native runtime terrain construction from the fixed hand-authored logical hex grid, reproducing the TS-08 reference numerically (tolerances, not bit-identical) and visually.
- **Three layers named:** logical/domain map (authoritative hex grid, gameplay truth) → terrain construction (deterministic derived surface, cut topology at cliffs) → presentation (mesh/material/collision/camera). The generated mesh never becomes authoritative gameplay state ([ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md)).
- **Blender role:** development/reference implementation only — never a runtime dependency and not the final source of the playable mesh. **Reference authority is the contract as a whole** (canonical logical grid, TS-08 algorithm/parameters, deterministic reference dataset, audit chain, accepted visual result); the committed Stage 3a `.blend` is one artifact, not the source of truth.
- **Parity concerns kept distinct:** geometric surface/topology → numerical parity against the reference dataset (exact topology comparison only where representations are deliberately matched); material/camera → visual parity; collision → must correspond to the generated surface, identical Blender topology not required.
- **Superseded (do not build on):** the HexPatch design chain (TERRAIN_MODEL.md §9–§16), the analytic per-hex kernel as height model, TS-07c virtual rails, TS-07d weighted curvature, TS-07b (never implement), and the TS-08 Stage 3b fitted cliff-panel experiment. External cliff props remain deferred.
- **Deferred, boundary recorded:** random/procedural generation of **logical map layouts** (future: map type + seed → generated grid through the same construction path). Generating the 3D mesh **from** the fixed grid is the current approved work. The grid currently embedded as `TERRAIN_MAP_JSON` in Blender tooling is an input-extraction problem; the first milestone slice establishes a canonical runtime-readable logical-map input without prematurely fixing its serialization format.
- **Post-parity, not part of parity acceptance:** unit height-following movement / 3D unit presentation.
- **Scope:** documentation and steering alignment only — no gameplay code, no terrain implementation, no Blender regeneration. Updated: TERRAIN_MODEL.md, TERRAIN_SURFACE_TARGET.md, PHASE_PLAN.md, ARCHITECTURE_PRINCIPLES.md, CURRENT_ARCHITECTURE.md, RENDERING.md, VISUAL_DIRECTION.md, MAP_MODEL.md, `tools/blender/terrain/README.md`, `tools/blender/terrain/TERRAIN_PROTOTYPE_MANIFEST.md`, constrained-implementer skill, workspace rule.

## 2026-06-28 — Terrain — TS-03 baseline recovery lock (manifest + traceability)

- **Decision:** Lock the recovered smooth **TS-03 variational-spline baseline** before any further terrain feature work. The smooth baseline shown in 2026-06-27 screenshots existed only as uncommitted working-tree code plus Blender artifacts; it was **not** in git history on `main` alone.
- **Recovery state:** Commit `248dc8b` on branch **`terrain-ts03-recovery-checkpoint`** preserves the full untracked toolchain, modified generator, and frozen baseline copy `terrain_handdrawn_test_map_full_01_variational_spline_BASELINE_2026-06-27.blend`. That checkpoint branch is **immutable**; working changes go on **`terrain-ts03-baseline`**.
- **Frozen baseline:** `*_BASELINE_2026-06-27.blend` is a read-only artifact. Runners must never overwrite it; `_save_blend` rejects any `*_BASELINE_*` output path.
- **Traceability additions (this slice only):** `tools/blender/terrain/TERRAIN_PROTOTYPE_MANIFEST.md` indexes every handdrawn-map prototype (id, runner, output, solver, flags, cliff/material behavior, status). Hard runtime logging banner in `generate_terrain_terrainmap_handdrawn_full_01.py` prints `PROTOTYPE_ID`, runner file, output filename/path, solver backend/class, and TS-05/06/07a/debug flags. Each `run_*_blend_regen.py` wrapper sets `PROTOTYPE_ID` and `RUNNER_FILE` before `main()`.
- **Headless audit:** `audit_ts03_baseline_blend.py` is strictly read-only supporting evidence for the frozen baseline (connectivity, loose geometry, material slots); visual confirmation remains manual in Blender.
- **TS-07b guard (not started):** Future TS-07b may **only** add extra cliff-rim TPS interpolation points before `solve_component_field` on the exact TS-03 path. It must not create a new solver, override `sample_world`, or alter mesh/wall/material/overlay/TS-05/TS-06/FEM/biharmonic code. Formulation: `Empire_of_Minds_Explicit_Cliff_Rim_Formulation_Long_Spec_v2.docx`.
- **Scope:** manifest, logging, read-only audit, frozen-path guard only. No terrain math, mesh, wall, material, or overlay behavior changes. No TS-07b implementation.

## 2026-06-27 — Terrain — select variational spline family as current research direction

- **Status:** **Research-direction decision, not a final implementation decision.** This records the current best-supported direction based on evidence gathered so far (HexPatch and GlobalBiharmonic investigations). It does **not** finalize a terrain algorithm.
- **Decision:** The current **primary research direction** is **variational spline methods**, specifically the **Thin-Plate / Polyharmonic Spline family with affine precision**. They are **currently the strongest known candidate family satisfying the required invariance properties** — **not** "the only correct solution." Current evidence is sufficient to prioritize this family for the next prototype, but **not** yet to declare it the final terrain model.
- **Evidence chain:**
  - **HexPatch (local interpolation) falsified:** local per-hex patch assembly produced visible hex-local artifacts on the canonical 168-tile map; the local modelling assumption does not yield a global landscape. HexPatch v1 is retained as a **diagnostic reference backend** only.
  - **Graph-Laplacian GlobalBiharmonic (TS-02) falsified the current discrete formulation:** the relaxation fixed point is the tensioned biharmonic with a **random-walk graph Laplacian** whose nullspace is `{constants}` only. It therefore **lacks linear precision** (planes carry spurious energy → bow toward a flat sheet) and the membrane component reintroduces `log r` point-load cusps. The failure is the **discrete operator + membrane term**, **not** evidence that point-center constraints are fundamentally insufficient. TS-02 is retained as a diagnostic reference backend.
- **Required mathematical properties** any future terrain solver must satisfy:
  - exact interpolation of tile-center elevations;
  - **affine precision** — constants reproduced exactly, planes reproduced exactly;
  - **no implicit rest elevation** — no attraction toward a flat reference sheet or mean; terrain determined entirely by tile elevations and topology;
  - a **global fairness objective**;
  - natural handling of **disconnected smooth components** created by cliffs.
- **Relationship between methods:**
  - **Thin-Plate Splines and Polyharmonic Splines** are the **primary research family**.
  - **Universal kriging with a thin-plate (intrinsic) covariance** is **mathematically very closely related** (reduces to the same interpolant); not a separate destination.
  - **FEM thin-plate with a cotangent/FEM Laplacian** is **not a competing idea** — it is a future **discretization / evolution path** within the same variational problem, advantageous once larger-scale constraints (area/edge) or mesh-based solving are wanted.
  - **MLS** and **Natural Neighbour** remain **valuable secondary techniques** for editing, previews, or local reconstruction, but are **not** the current primary direction.
- **Level of selection (explicit):** only the **research family** is selected here. The chain **research family → specific mathematical formulation → numerical discretization → implementation** remains open below the first level; future work is free to choose the most appropriate formulation and discretization within the selected family.
- **Scope:** docs/decision only (T2 docs-only). No solver code, no equations, no numerical formulation, no prototype in this entry. Full direction: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §17**.

## 2026-06-27 — Terrain — pivot to Global Terrain Optimization (TerrainSolver framework)

- **Decision:** Pivot terrain surface generation from **local per-hex patch assembly** to **Global Terrain Optimization**: hexes define constraints (exact tile-center height, C¹ smooth edges, cliff-split domains), and the surface emerges from solving a **global constrained fair-surface problem** per smooth-connected component. Visual evaluation on the established large map (`handdrawn_test_map_full_01`, 168 tiles) falsified the local patch modelling assumption; this is treated as a modelling conclusion, not a bug.
- **Framework:** Introduce a **`TerrainSolver`** interface in `tools/blender/terrain/eom_terrain_solver.py` with pluggable backends: **IDW** (reference), **HexPatch v1** (diagnostic reference), **legacy sector**, and reserved **`global_biharmonic`** (TS-02). Backend selection derives from existing generator flags by default; no behavior change in TS-01.
- **HexPatch v1 retained as reference:** §15–§16 HexPatch Mathematics v1.0 remains implemented and selectable for comparison; it is **not** assumed to be the final terrain model.
- **Canonical benchmark:** The established large terrain map is the **primary and exhaustive** visual/mathematical benchmark. No new toy evaluation maps.
- **Leading solver candidate (TS-02):** Iterative fair-surface relaxation (biharmonic-with-tension) on the cliff-cut triangulation, with tile centers Dirichlet-pinned; exact sparse biharmonic deferred pending dependency/conditioning review.
- **Scope (TS-01):** Architectural plumbing only — behavior-preserving wrappers and backend selection; no formula changes, no global solver implementation yet.

## 2026-06-26 — Terrain planning — freeze HexPatch Mathematics v1.0

- **Decision:** **Freeze** the HexPatch **smooth surface core** as **HexPatch Mathematics v1.0** — the canonical implementation specification for SharedCorner, SharedRibbon, the **HexPatch side-blend transfinite operator**, center bubble, and surface evaluation. Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §15–§16**.
- **IDW rejected:** the first-slice inverse-distance Hermite patch operator remains **falsified** (§14); it is not the canonical interior.
- **Operator selected:** **HexPatch side-blend transfinite operator** (`D_i = ∏_{j≠i} h_j²`, `Φ_i = D_i/ΣD_k`, `R_i = b_i + h_i·d_i`, `S_patch = Σ Φ_i R_i`). Do **not** label this operator "Wachspress-Hermite"; Wachspress coordinates are reference-only (§15.3).
- **Retained:** SharedCorner (`g_V = M⁺b`, component-scoped `c_V`), SharedRibbon (quartic `b(t)` + quadratic `d(t)`), center bubble with pinned **`β(x) = ∏ S(h_i/a)`**.
- **Final definitions pinned:** non-SSC `c_V` = component-scoped mean of canonical center heights; `g_V` = pseudoinverse height-fit (no ribbon data); `d(t)` = unique quadratic through endpoint normals and signed midpoint `d_m = ε_T · S_low`; endpoint parameter slopes `b'(0)=ℓ·σ₀`; unified edge parameter `t` / operator `s_i(x)` mapping (§15.3).
- **Smooth core implementation-complete:** mathematics and construction algorithm (Stages 0–8) are frozen as the source of truth for future code; release gate §15.10 lists mandatory audits (H1–H10, edge/cross-deriv reproduction, corner C1/G1, center exact, no-spoke, operator-level affine precision, smooth-edge mismatch 0, pre-bubble drift report, deterministic rebuild, visual regeneration).
- **Cliff Model v1 deferred:** cliff-lip interior `b_lip, d_lip` on `(0,1)` and cliff-wall geometry are **out of scope** for v1.0. HexPatch consumes cliff edges only through the fixed `(b_e, d_e)` interface with O2 endpoint rules (§15.7).
- **Supersedes:** stale "free" wording for `β`, `g_V`, non-SSC `c_V`, and `d(t)` in earlier §§11–13; §14.6 gate is subsumed by §15.10 for the side-blend operator slice.
- **Not in this entry:** no implementation; no code changes; no blend regeneration; docs-only (T2 docs-only).

## 2026-06-26 — Terrain planning — reject IDW Hermite HexPatch operator (falsification)

- **Decision:** **Reject** the first HexPatch prototype's **inverse-distance Hermite transfinite blend** (`1/d²` Shepard-style edge weights with bolted value + derivative terms) as the **canonical patch interior operator**. It was a **temporary slice-1 substitute** only. Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §14**.
- **Supersedes:** any implicit authorization to tune, extend, or rely on the IDW operator as the HexPatch interior. SharedCorner, SharedRibbon (§12), and the center bubble anchor (§13) are **not** superseded.
- **Objective evidence** (`handdrawn_test_map_full_01`, 168 tiles): smooth-edge height mismatch **≈ 0**; G1 ribbon audit **passed** (ε = 2×10⁻³); boundary reproduction **passed**; cross-derivative reproduction **passed**; **center drift before bubble very large** (max **≈ 0.74**, mean **≈ 0.19**, **118 / 168** tiles warned); **no-spoke probe failed** (max derivative discontinuity **≈ 0.47**). Visual output: bubble hills, edge collars, butt-shaped edge transitions, persistent interior discontinuities — **map-wide**, not isolated.
- **Mathematical reason:** IDW is a **normalized boundary average**; cannot create interior volume above/below boundary data without a **dominant external bubble**; **not linearly precise** (cannot reproduce local planes/ramps); **singular 1/d² weights** produce edge lobes and spoke-like interior influence; value and derivative terms are **bolted together** rather than one Hermite transfinite basis. Seam audits can pass while interior shape is wrong.
- **Canonical target (superseded by §15):** **HexPatch side-blend transfinite operator** — affinely precise at operator level, intrinsic Hermite boundary interpolation, non-singular weights, no sector/spoke dependence; center bubble **only as small anchor** (§13), not main terrain shaper.
- **Do not conflate with:** cliff lip placeholder behaviour; future ribbon/corner data refinement; possible G2/shading continuity questions.
- **Implementation gate (future):** next slice must **replace** IDW with the §15 side-blend operator, not tune IDW. Required audits: see **§15.10**. Regression: smooth-edge mismatch **0**; smooth/cliff counts unchanged; SSC continuity; cliff edges discontinuous.
- **Not in this entry:** no implementation; docs-only (T2 docs-only).

## 2026-06-26 — Terrain planning — adopt HexPatch center bubble anchor (fixed center height only)

- **Decision:** Lock the **HexPatch center invariant** for the sectorless transfinite patch architecture (design of record only). Tile center height is fixed to the canonical elevation height **`z_center = elevation · elevation_step`**. This is a **point constraint only** — not a flat terrace, not zero slope, not zero curvature, not a planar interior. Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §13**.
- **Bubble anchor:** augment the boundary-driven patch with **`S_final(x) = S_patch(x) + Δz · β(x)`**, where **`Δz = z_center_canonical − S_patch(center)`**, **`β(center) = 1`**, **`β = 0`** and **`∇β = 0`** on the hex boundary, and **`∇β(center) = 0`**. Center height exact; boundary ribbons, edge G1 (§12), and corner jets untouched; center tangent inherited; no sector/spoke artifact.
- **Revises:** interim HexPatch recommendation of a fully emergent center. The prior objection to hard center pinning applied only to the **old six-sector fan**; symmetric bubble on the sectorless patch does not create spokes.
- **Semantics:** tile center = geometric manifestation of the authoritative gameplay elevation sample; **domain integer elevation remains authoritative** for rules; mesh Z is presentation.
- **Guardrails:** bubble is not a rescue for bad boundary data; **drift audit** (max/mean before correction); **warn/lint** if drift exceeds threshold rather than silent huge correction; future features (e.g. rivers) may override the anchor deliberately.
- **Scope:** terrain-surface math only. **No changes** to JSON, cliff graph, edge classification, gameplay, materials, Godot, or math core in this entry.
- **Implementation gate (future):** center exact after bubble; boundary value + normal derivative unchanged; smooth-edge mismatch **0**; G1 ribbon audit passing; no-spoke probe clean; drift audit reported before correction.
- **Not in this entry:** no implementation; docs-only (T2 docs-only).

## 2026-06-26 — Terrain planning — adopt Smooth Ribbon G1 gate (preserve 0.69357 midpoint, share tangent)

- **Decision:** Lock the **Smooth Ribbon G1 gate** as the smooth-edge **interface invariant** for the shared Hermite ribbon + HexPatch side-blend transfinite operator (§15). Every smooth edge owns one shared ribbon: **`h_mid = z_low + 0.69357 · Δ`** (canonical 7-hex midpoint fraction, **preserved**) and **shared cross-edge tangent magnitude `m = S_low`**, where `S_low = (ρ · Δ / apothem) · P'(1)` with `ρ ≈ 0.69357` and `P` the approved smootherstep 7-hex profile. **Both adjacent tiles must use the same `h_mid` and `|m|`; each applies `d_m = ε_T · S_low` with opposite sign.** Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §12**, pinned formulas **§15.6–§15.8**.
- **Theorem (gate reason):** With fixed zero-slope tile centers and identical canonical half-profiles on both sides, **G1 across the shared midpoint requires `ρ = 0.5`**. At `ρ = 0.69357` the two half-profile slopes at the midpoint differ by **`ρ / (1 − ρ) ≈ 2.26`**. Height continuity alone is **insufficient** for G1; an explicit shared tangent is required.
- **Gate choice:** **Do not** replace 0.69357 with 0.5. **Preserve** the 7-hex low-side canonical center→midpoint profile. **Gain G1** by adding and sharing the cross-edge tangent, **not** by moving the midpoint. **C2 is not enforced**; high-side curvature adjustment near the edge is accepted.
- **Rejected:** hard 0.69357 with no shared tangent (guaranteed slope kink); symmetric 0.5 midpoint (discards approved low-side rise); hybrid gold-standard-only 0.69357 branching (subsumed by chosen option).
- **Scope:** terrain-surface math decision only. **No changes** to gameplay, cliff-edge graph, edge classification, JSON/maps, materials, Godot, or math core in this entry.
- **First implementation slice (future, gating):** shared ribbon tangent data; **G1 audit** (cross-edge slopes from both tiles); regression smooth-edge mismatch **0**; regression low-side profile matches canonical 7-hex curve; high-side monotonic/no-overshoot; flat delta-0 flat; SSC/cliff-adjacent cases pass C0 and G1 where smooth.
- **Not in this entry:** no implementation; docs-only (T2 docs-only).

## 2026-06-25 — Terrain planning — adopt Mid-Edge Invariant as next canonical terrain evolution

- **Decision:** Lock the **Mid-Edge Invariant** as the **next** canonical evolution of the terrain surface model (design of record only). For every resolved **smooth** edge, the cross-section **hex center → edge midpoint** must follow **exactly** the approved **7-hex single-hill curve** for the corresponding elevation delta (`sample_radial_height` / smootherstep semantics, `HILL_RADIUS = 2.2 · HEX_RADIUS`). **Edge midpoint** is unambiguous (exactly two tiles; no corner / SSC / cliff ambiguity). **Corners** are **reconciliation zones** (edge midpoint → corner) and may locally deviate (SSC, §9). Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §11**.
- **Decomposition:** **A.** Canonical edge profile (center → edge midpoint). **B.** Corner reconciliation (edge midpoint → corner). SSC and mixed-corner logic belong only in **B**; mid-edge heights in **A** are structurally independent of SSC.
- **Center / corner heights:** Tile **centers** for profile **A** must be **canonical** (`elevation · elevation_step`), not neighborhood weighted means. **Corner** heights remain **free reconciliation scalars** in **B**.
- **Supersedes (as primary visual fix):** the earlier design-review recommendation of a **global single-valued radial field**. That direction removes seams but retains weighted-mean **midpoint sag**; the Mid-Edge Invariant targets sag **by construction** and inherits seam-free mid-edge behaviour from the local two-hex profile.
- **§10 SharedEdgeCurve (current slice):** solved **boundary continuity** (zero smooth-edge mismatch) but **not slope shape** — interior remains the weighted-mean radial kernel; only the outermost boundary row is snapped. Quantitative gap at delta-1 mid-edge: current kernel ≈ **50%** of one step vs approved prototype ≈ **69%** (~0.078 world units at `elevation_step = 0.4`).
- **Falsification (design review):** no valid counterexample found that prevents C0 corner reconciliation while midpoints are fixed; residual risks are reconciliation-zone **C1** quality and high curvature at sharp-delta corners only.
- **Gating validation (future implementation):** midpoint profile matches approved 7-hex curve; smooth-edge mismatch remains zero; SSC continuity remains passing; corner reconciliation remains local; 7-hex baseline remains visually preserved; determinism and cliff-edge authority unchanged.
- **Not in this entry:** no implementation; **no changes** to math core, Blender backend, materials, JSON/maps, cliff graph, or prototype scripts. Docs-only (T2 docs-only).

## 2026-06-25 — Terrain — adopt SharedEdgeCurve with symmetric-average boundary snap

- **Decision:** Introduce a deterministic **SharedEdgeCurve** per resolved **smooth** edge in the pure math core. Interior samples use the **symmetric average** of both tiles' post-SSC radial samples; endpoints are **pinned** to the shared corner value (SSC `target_z` at SSC corners, otherwise symmetric average at the corner). Backends **snap boundary-row** top vertices to `shared_edge_z_at()` so both tiles share identical Z at the edge by construction. Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §10**.
- **Rejected for first slice:** backend-only edge cache (no Godot parity); full replacement of radial interior sampler with analytic kernel (appearance risk); near-edge interior blend band (deferred).
- **Unchanged:** edge classification, cliff-edge graph, JSON, materials, global curvature constants, SSC deformation logic, cliff-wall placement semantics.
- **Gating validation:** smooth/cliff edge counts unchanged; SSC continuity 20/20; smooth-edge continuity mismatch → 0 on full map; cliff fill 78/78.

## 2026-06-24 — Terrain planning — adopt local mixed-corner deformation while preserving authoritative edge semantics

- **Decision:** Lock the mixed-corner policy for the canonical terrain model. **Edge classification stays authoritative**: a smooth edge is a smooth transition, a cliff edge is a hard, movement-relevant discontinuity for its **full** gameplay edge. **Cliff height/gap is defined from the resolved edge transition and integer elevation delta** (`|Δelevation| · elevation_step`), **never** from smoothed corner heights. Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md) §9**.
- **Rejected — full shared-corner ownership / full-edge taper:** giving the whole corner-incident smooth component one shared corner height and letting the cliff gap follow from it. It tapers cliffs to zero at bridged corners and, when **both** endpoints are bridged (reachable under the default rule and via overrides), **erases the cliff along its entire length**, making geometry contradict the resolved transition and breaking the "edge is authoritative" contract.
- **Accepted — bounded local corner deformation (SSC only):** "edge owns the edge; corner may locally deform nearby surface samples." At SSC corners (`A↔B` smooth, `B↔C` smooth, `A↔C` cliff) a **small, bounded** top-surface deformation near the shared corner (guideline **last 10–30%** of the relevant edge/sector, decaying to zero before mid-edge) makes adjacent **smooth** surfaces meet cleanly. It must **not** redefine the cliff edge, move its endpoints, or reduce its gap along the rest of the edge; most of the cliff edge stays visually and geometrically a cliff.
- **Scope:** **visual/top-surface resolution rule only, not a gameplay rule.** Resolved transitions, the **authoritative cliff-edge graph**, and movement-blocking semantics are unchanged. SSS/SCC/CCC corners need no special handling.
- **Gating validation:** approved 7-hex baseline must stay **inert** (no SSC corners there); SSC and both-endpoints-bridged fixtures must show clean smooth meeting with **no** seam and a **retained non-zero** elevation-defined cliff gap; deformation must be deterministic and order-independent across Blender and future Godot backends.
- **Not in this entry:** no implementation; **no changes** to Blender terrain code/math, materials, gameplay, Godot, or prototype scripts. Docs-only (T2 docs-only).

## 2026-06-23 — Terrain planning — adopt heightfield + edge constraints as canonical terrain model

- **Decision:** Adopt **heightfield + edge constraints** as the canonical Empire of Minds 3D terrain model for hand-authored and future procedural elevation maps. Source of truth is an integer **heightfield** (`{q, r, elevation}`, world height `(elevation - base) * elevation_step`) plus a **TerrainMap IR** carrying **derived edge transitions + sparse explicit overrides** (`abs(delta) > threshold ⇒ cliff` by default; overrides can force a cliff even at delta = 1). Full design of record: **[docs/TERRAIN_MODEL.md](TERRAIN_MODEL.md)**.
- **Curvature:** The **analytic per-hex kernel** (`generate_terrain_prototype.py`: `build_corner_height_map`, `sector_barycentric_xy`, `sector_edge_height`, `analytic_surface_height`) is **canonical for general maps**. The **radial single-hill kernel** (`sample_radial_height` in the approved single-patch PBR baseline) is only a **special visual prototype** for the one-hill case and does not generalize. No new smoothing model is introduced.
- **Cliffs:** Smoothing domains are **connected components after removing cliff edges**; **corner heights are computed per smoothing domain**; cliffs **do not participate in smoothing** (the far side does not exist for a domain). Cliff/ravine edges are **internal hard borders, not terrain slopes**. The prior global-corner-map + `max()` hack and the `importlib`/`inspect.getsource` monkeypatch approach in the handdrawn test are **retired** in favor of a pure deterministic **math core** that Blender and future Godot backends consume.
- **Cliff walls:** **placeholder presentation** in the first model (simple/hidden/dark/minimally capped; no wall UV work). The **cliff-edge graph is an authoritative, deterministic output** for **later rock/cliff prop placement** (e.g. Meshy-generated props placed along the edge graph).
- **Gating validation:** appearance parity of the analytic kernel vs the approved 7-hex baseline.
- **Not in this entry:** no implementation; **no changes** to prototype scripts, materials, gameplay, or Godot. Docs-only (T2 docs-only).

## 2026-06-11 — Presentation slice — tech tree building reward display

- **Decision:** Tech-tree science nodes show gameplay-enforced **building** rewards from **`ProgressDefinitions.concrete_unlocks`** + **`BuildingDefinitions`** via **`TechTreeBuildingRewards`** (presentation helper). Each reward row: building **display_name**, yield icon (**food** / **production** / **science** / **coin** from **`yield_icons/`**), **`+N`** value; **housing** uses compact **`H`** glyph fallback (passive recorded stat). **No** gameplay/domain rule changes.
- **Tests:** **`test_tech_tree_building_rewards.gd`**, **`test_tech_tree_preview_overlay.gd`** reward-node coverage.

## 2026-06-11 — Progression slice — remaining Ancient city building rewards (batch)

- **Decision:** Batch-enforce five Ancient science → building rewards via the existing registry-driven **`build_building`** path: **`seasonal_calendars`** → **`storage_hall`** (**+1 Food**); **`textile_work`** → **`weaver_hut`** (**+2 Coin**); **`mudbrick_construction`** → **`mudbrick_housing`** (**+2 Housing**, recorded/displayable only); **`glyphic_records`** → **`archive_hut`** (**+2 Science**); **`bronze_alloying`** → **`armory`** (**+1 Production**). All projects cost **2** production. **`BuildingDefinitions.yield_effects`** extended with **`housing`** (defaults **0**); **`CityYields.building_housing_total`** + **`yield_breakdown_for_city`(..).`housing`** report it without affecting growth/capacity/legal actions. **No** new per-building **`CityYields`** helpers. Replaced metadata-only building ids (**`loom_shed`**, **`mudbrick_walls`**, **`record_house`**, **`bronze_forge`**) on those science rows.
- **Tests:** **`test_ancient_city_buildings_batch.gd`**.

## 2026-06-11 — Progression slice — counting_marks Storehouse Ledger building (third enforced science reward)

- **Decision:** **`counting_marks`** **`building` / `storehouse_ledger`** unlock gates **`build:storehouse_ledger`** (cost **2** production); **`BuildingDefinitions`** adds **+2 Coin**; generic **`build_building`** / **`CityYields`** path only — **no** new **`CityYields`** helpers. **`tally_ledger`** action remains metadata-only.
- **Tests:** **`test_storehouse_ledger_build_flow.gd`**.

## 2026-06-11 — Progression slice — registry-driven building yield effects

- **Decision:** Add **`BuildingDefinitions`** (`game/domain/content/building_definitions.gd`) with per-building **`yield_effects`**; **`CityYields.building_yield`** delegates to **`BuildingDefinitions.yield_effects`**. **Palace**, **Hearth**, and **Pottery Workshop** moved into the registry; unknown building ids yield **zero**. Per-building helpers (`palace_yield`, `hearth_yield`, …) **removed**.
- **Unchanged:** science unlock gating, **`CityProjectDefinitions`**, production costs, **`build_building`** delivery path.

## 2026-06-11 — Progression slice — pottery_craft Pottery Workshop building (second enforced science reward)

- **Decision:** **`pottery_craft`** **`building` / `pottery_workshop`** unlock gates **`build:pottery_workshop`** (cost **2** production) using the same **`build_building`** / **`building_completed`** path as Hearth; **`CityYields`** adds **+1 Food** per workshop. **`ProgressDefinitions`** row uses **`pottery_workshop`** (replaces metadata-only **`kiln`** id for this embryo). Hearth unchanged.
- **Tests:** **`test_pottery_workshop_build_flow.gd`**.

## 2026-06-11 — Progression slice — controlled_fire Hearth building (first enforced science reward)

- **Decision:** **`controlled_fire`** **`building` / `hearth`** unlock now gates **`build:hearth`** (**`CityProjectDefinitions`**, cost **2** production). Completion delivers **`hearth`** into **`City.building_ids`** via **`building_completed`** engine log; **`CityYields`** adds **+1 Production** per Hearth. **`camp_clearing`** / modifiers remain metadata-only. **Settler** baseline unchanged.
- **Gating:** **`CityProjectDefinitions.is_project_unlocked`** checks **`building`** targets for **`build_building`** rows; **`produce_unit`** rows still use **`city_project`** targets.
- **Tests:** **`test_hearth_build_flow.gd`**.

## 2026-06-11 — Progression slice — auto-target science tree order

- **Decision:** **`ScienceAvailability.available_for`** preserves **`ProgressDefinitions.ids()`** curated tree order (no alphabetical re-sort). **`ScienceTick`** auto-target and **`SciencePanel`** effective-research display use the **first** available id in that order. **`locked_for`** / **`completed_for`** stay **alphabetical** for stable HUD lists. Explicit **`SetCurrentResearch`** / **`current_research_id`** unchanged.
- **Rationale:** Aligns auto-research with the documented Ancient column order (**`foraging_systems`** before **`controlled_fire`** at game start) without changing costs, prerequisites, or unlock bundles.

## 2026-06-03 — Slice **C14d-final** — Cloud alpha external test passed (docs-only checkpoint)

- **Decision:** Treat **C14d** cloud-alpha as **validated for external play** after a successful two-player test: exported **Windows** zip + **`Start Empire Cloud Alpha.bat`** → **`https://cloud.thewizardsapprentice.org`**, second tester on another home network (Niklas). Full capability list and limitations: **`docs/CLOUD_PLAY.md`** (C14d cloud-alpha milestone), **`docs/CLOUD_ALPHA_RELEASE.md`**, **`docs/VALIDATION_CHECKLIST.md`** (C14d-final).
- **Distribution:** **Zip + batch launcher** for alpha; **installer** and **code signing** **deferred** (unsigned exe; Smart App Control blocked first external launch — documented as Windows policy, not game bug).
- **`EOM_CLOUD_PROFILE`:** local credential-store path only; **not** sent to server; required for two Godot instances on one PC; optional across machines.
- **Not in C14d-final:** runtime/code/server/Docker/Caddy/gameplay changes; automated test runs (T2 docs-only).

## 2026-06-03 — Slice **C14d-4g** — Staging civ → ongoing player identity

- **Decision:** On auto-start, copy per-seat staging **`faction_id`** into snapshot **`player_factions`** (`{"0":"paris",…}`). Godot **`CloudPlayerIdentity`** registry (via **`PlaytestPlayerDisplay`**) drives contact strip, turn labels/banners, and accents from chosen civ — not hardcoded actor 0/1 → Västervik/Malmö. Unknown ids → **"Unknown civilization"** + warning (no silent Malmö/Paris swap). Hotseat unchanged when registry empty.
- **Tests:** server **`test_player_factions_c14d4g.py`**; Godot **`test_cloud_player_identity_c14d4g.gd`**.

## 2026-06-03 — Slice **C14d-4f** — Cloud TurnStatusPanel suppression

- **Decision:** In cloud ongoing play, hide **`HudCanvas/TurnStatusPanel`** (lower-right “{Civ}'s turn” / “Turn N”). Keep **`PlayerContactStrip`** chips (current-player highlight) and C14d-4b small **“Other player’s turn”** waiting line. **`TurnStartBanner`** (C14d-4d local-seat gating) unchanged. Local hotseat still shows **TurnStatusPanel**.
- **Tests:** **`test_cloud_turn_panel_c14d4f.gd`** in Godot slice **`c14d`**.

## 2026-06-03 — Slice **C14d-4e** — Staging civilization terminology & display names

- **Decision:** Player-facing staging term is **civilization/civ** (Godot labels/messages). Internal API/schema unchanged: **`faction_id`**, **`available_factions`**, **`faction_taken`**, etc. Server staging registry **`display_name`** values align with **`docs/FACTION_IDENTITY.md`** debug profiles: **`malmo`** → **Malmöfubikkarna**, **`vastervik`** → **Västerviksjävlarna**, **`paris`** → **Pajasarna från Paris** (not the short city names). Godot uses server **`display_name`** in dropdown/read-only slots (no local fallback drift).
- **Tests:** server **`test_faction_display_names_c14d4e.py`**; Godot **`test_cloud_staging_civ_terminology_c14d4e.gd`** in slice **`c14d`**.
- **Not in C14d-4e:** gameplay rules, Docker/Caddy, lifecycle, broad **`faction_*` field renames**.

## 2026-06-03 — Slice **C14d-3** — Godot staging UI + dual-token credential store

- **Decision:** **Create Cloud Match** and **Join/Continue setup** route to **`cloud_staging.tscn`** (not **`main.tscn`**) until server **`status=ongoing`**. One credential store entry per **`(server_url, match_id)`** holds **`host_token`** (admin: rename) and **`seat_token`** (claim, faction, ready, gameplay) via **`merge_entry`** — claim must not overwrite host. Legacy rows with only **`seat_token`** field migrate **`ht_…` → host_token**, **`st_…` → seat_token**.
- **BootIntent:** **`MODE_CLOUD_STAGING`** with **`host_token`**, **`seat_token`**, **`actor_id`**, **`display_name`**; staging status text **"Entering staging…"** (not gameplay reconnect wording). **`set_cloud_reconnect`** unchanged for ongoing resume with **seat token only**.
- **Staging UI:** two seats, manual **Refresh**, claim / faction / ready via server C14d-1 endpoints; auto-transition to gameplay when summary **`status=ongoing`** and local **seat_token** exists; host-only ongoing shows **"Choose a player slot…"** (no host-as-all-players).
- **Front door:** saved button **Resume match** vs **Continue setup**; open list **Join {display_name}** (no match_id/tokens in UI).
- **Not in C14d-3:** waiting/read-only turn UX (C14d-4), polling, server/deploy changes.
- **Tests:** Godot slice **`c14d`** — **`test_cloud_staging_c14d.gd`** + credential/boot/lobby tests.

## 2026-06-03 — Slice **C14d-2** — Server lifecycle: auto-start, first player, action gate

- **Decision:** When all seats are claimed, have a valid faction, and **`ready=true`**, the final **`POST …/ready`** auto-starts the match: **`status=ongoing`**, **`started_at`**, **`first_player_id`**, snapshot **`turn_state.current_index`** updated (revision unchanged). First player: **`sha256((match_seed or match_id) + ":first_player")`** → index mod **`len(players)`**; not host/client-chosen. Append optional **`match_started`** event to **`events.jsonl`**.
- **Action gate:** **`POST /actions`** on meta v2 **`staging`** returns **`accepted=false`**, **`reason=match_not_ongoing`** (after credential gate). No meta / v1 meta → permissive (ongoing) as before.
- **Lobby summary:** ongoing rows may include **`first_player_id`**; **`ready_to_start`** is false when not staging.
- **Not in C14d-2:** manual **`/start`**, Godot UI, gameplay/faction effects, Docker/Caddy, accounts/realtime.
- **Tests:** **`test_auto_start.py`**, **`test_action_status_gate.py`**; **`create_staging_match`** vs **`create_seated_match(start_ongoing=True)`** in **`match_helpers`**.

## 2026-06-03 — Slice **C14d-1** — Server staging seat config (faction + ready)

- **Decision:** Extend **`meta.json` v2** (additive, not v3) with per-seat **`faction_id`** (default **`null`**), **`ready`** (default **`false`**), optional **`claimed_at`** / **`ready_at`** ISO timestamps, and match-level **`match_seed`** set at create. Staging faction registry (metadata only, no gameplay): **`malmo`** → Malmö, **`vastervik`** → Västervik, **`paris`** → Paris.
- **API:** **`POST /v1/matches/{id}/seats/{actor_id}/faction`** body **`{"faction_id":"…"}`** and **`POST …/ready`** body **`{"ready":true|false}`** — require **`X-Empire-Seat-Token`** for that seat only (**`seat_token_actor_id`**; host token **`invalid_seat_token`**). Both return token-free **`lobby_summary`** (same fields as **`GET /v1/matches`** row, including **`available_factions`**, per-seat **`faction_id`** / **`ready`**, derived **`ready_to_start`**). Rejects: **`faction_unknown`**, **`faction_taken`**, **`seat_not_claimed`**, **`faction_required`** (ready without faction), **`match_not_in_staging`**, **`missing_seat_token`** / **`invalid_seat_token`** / **`seat_not_allowed`**.
- **Explicitly not in C14d-1:** auto-start (**staging → ongoing**), first-player selection, action gating while staging, Godot/UI, gameplay/faction effects, Docker/Caddy/deploy.
- **Tests:** server slice **`c14d`** — **`test_faction_select.py`**, **`test_seat_ready.py`**, extended **`test_seats.py`** / **`test_lobby_list.py`**.

## 2026-06-03 — Slice **C14d-0** — Cloud staging authority decision checkpoint (docs-only)

- **Decision (no runtime code):** Lock the cloud-staging model before implementing C14d. Cloud alpha is **async-first / loosely coupled** — players need **not** be co-present; staging lives on the **server**; clients hold **credentials only**.
  - **Host-token (`ht_…`) = match owner/admin** (rename / manage staging+settings / delete-abandon / future admin-debug), **not** normal gameplay identity. Host-as-all-players is **dev/debug only**.
  - **Seat-token (`st_…`) = gameplay identity** for exactly one `actor_id` (claim slot, choose faction/civ, ready/unready, play that actor once ongoing).
  - **Async staging:** create → `status=staging` (server-persistent) → host lands in **staging area** (not gameplay) → host/other players claim a seat, choose faction/civ, ready up across separate sessions.
  - **Auto-start, no manual host-start:** when all required seats are **claimed + faction-selected + ready**, the **server** transitions **staging → ongoing** and picks the first player. **Alpha:** exactly **2 seats**; factions **Malmö** + **Västervik** (Paris if easy, else near-future).
  - **Status model:** prefer **`status=staging`** with a **derived `ready_to_start`** (all seats claimed + faction + ready) → auto-start sets **`status=ongoing`** (seats/settings locked). **No** separate `status=ready` unless a strong reason emerges.
  - **First player chosen by server**, deterministically (e.g. `deterministic_hash(match_seed_or_match_id + "first_player") % player_count`), **not** implicitly host, **never** client-chosen.
  - **Ongoing async UX:** read-only/waiting view on others’ turns (“Malmö’s turn” / “You are playing as Västervik” / “Waiting for Malmö”) with **manual Refresh** / **Back**; **no** realtime/polling required in v1.
  - **Delete/abandon** is a future **host-token** action; **early finish/concede** is a separate future lifecycle feature, not part of initial staging.
- **Out of scope:** server endpoints/schema, Godot UI, faction-selection details, accounts/private/invite, polling/realtime, AI, and the actual auto-start/lock enforcement (later C14d slices).
- **Docs:** [CLOUD_PLAY.md](CLOUD_PLAY.md), [CLOUD_PLAY_DIRECTION.md](CLOUD_PLAY_DIRECTION.md), [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md), [TESTING.md](TESTING.md). **Docs-only:** no Godot/server/test/deploy/gameplay change.

## 2026-06-02 — Slice **C13a** — Player seats / invite tokens (cloud-alpha access)

- **Decision:** New matches write **`meta.json`** (beside **`snapshot.json`**) with per-seat tokens (**`st_`**) and optional **host token** (**`ht_`**, acts for all seats in that match — alpha/dev convenience, not accounts). **`POST /v1/matches/{id}/actions`** on seated matches requires header **`X-Empire-Seat-Token`**; server verifies **`action.actor_id`** is allowed by the token, then runs existing gameplay gates unchanged. **`GET /v1/matches/{id}`** and **`GET .../legal-actions`** stay ungated in C13a. Tokens are **not** in snapshot/events/**GET** response. Legacy matches without **`meta.json`** remain permissive. Godot: **`EOM_CLOUD_SEAT_TOKEN`** / **`Main.cloud_seat_token`**; create auto-uses **`host_token`** when unset; full tokens logged only when **`EOM_CLOUD_DEBUG=1`**.

## 2026-06-02 — Slice **C12b** — Cloud explored-map memory in snapshot v2

- **Decision:** Persist per-player **explored** tiles in authoritative snapshot **`visibility_state`** (`by_owner` + `explored` coord pairs). Server updates visibility on **`move_unit`**, **`found_city`**, and **`attack_unit`** (same radii/rules as Godot **`PlayerVisibilityState`**). Godot cloud adapter restores **`visibility_state`** from snapshot instead of re-seeding from current unit/city sight only. Legacy snapshots without the field seed on read (same as pre-fix reconnect). **Out of scope:** fog privacy, cross-player reveal, presentation-only caches, hotseat path changes.
- **Local hotseat:** unchanged — still client **`GameState.visibility_state`** via **`try_apply`**.

## 2026-06-02 — Slice **C12a** — Cloud Alpha deploy foundation (Hetzner + Docker + Caddy)

- **Decision:** Add repo-tracked **`server/Dockerfile`**, **`deploy/hetzner/docker-compose.yml`**, and **`deploy/hetzner/Caddyfile`** for **empire-cloud-01** (`62.238.44.6`). **Caddy** serves **only** **`cloud.thewizardsapprentice.org`** with automatic HTTPS; **FastAPI** stays on the internal Docker network (**`expose: 8000`**, no host **`ports`** for the API). Match persistence reuses existing **`EMPIRE_SERVER_DATA_DIR=/app/data`** (writes under **`/app/data/matches/`**) on named volume **`empire_match_store`** — **no** new env var and **no** server code change. **Out of scope:** Postgres, auth/seats/accounts, polling/realtime, AI/LLM, new endpoints, gameplay/schema changes, SiteGround SSL for the subdomain, CI/CD automation.
- **Local dev:** unchanged — **`uvicorn`** from **`server/`**; Godot default **`http://127.0.0.1:8000`** when cloud is off or unset.
- **Docs:** [DEPLOY_HETZNER.md](DEPLOY_HETZNER.md); updates to [CLOUD_PLAY.md](CLOUD_PLAY.md), [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md).

## 2026-06-02 — Slice **C11** — cloud combat presentation v0 (additive **`event`** in action response)

- **Decision:** Accepted **`POST /v1/matches/{id}/actions`** responses include additive **`event`** (same object appended to **`events.jsonl`**). Godot cloud client uses **`event.attacker_position`** / **`defender_position`** to fire **`CombatClashBurstView`** before applying the authoritative snapshot; **`combat_animation_request_from_response`** never infers damage/outcome. Missing/invalid **`event`** → immediate snapshot apply. Only cloud **`attack_unit`** uses the animation path; other actions unchanged. **Out of scope:** damage popups, death fade, sound, polling, replay-on-reconnect, local hotseat changes.
- **Local hotseat:** unchanged — still **`GameState.try_apply`** + existing **`CombatClashBurstView`** in **`SelectionController`**.

## 2026-06-01 — Slice **C10** — server-authoritative **`attack_unit`** (Local Combat 0.1 cloud parity)

- **Decision:** **`POST /v1/matches/{id}/actions`** accepts **`attack_unit`** with **`attacker_id`** + **`defender_id`** only (no client-supplied **`from`**/**`to`**). Server **`combat_rules.py`** resolves damage/retaliation/death deterministically (Godot **`CombatRules`** parity); **`attack_unit.apply_with_result`** sets attacker **`remaining_movement = 0`**. **`GET .../legal-actions`** selection mode enumerates adjacent enemy **Warrior** attacks; Godot cloud client highlights defender hexes and posts normalized payloads. **Out of scope:** clash animation (C11), city/ranged combat, AI combat, event replay, polling, schema v3, new endpoints.
- **Local hotseat:** unchanged — still **`GameState.try_apply`** + existing combat presentation.

## 2026-05-17 — Authority Pivot — Python/FastAPI canonical gameplay authority

- **Decision:** Commit to **`server/`** (Python/FastAPI) as the **canonical** target for **rules, validation, state mutation, action log, snapshots, and `state_hash`**. Godot’s **`game/domain/`** + **`GameState.try_apply`** remain **legacy** until **cutover is proven**; **do not delete** legacy domain until post–playtest cleanup. **Local hotseat** will run against **localhost authority**; **cloud** uses the **same** authority codepaths with **different base URL/transport**. Unrelated feature work **pauses** until the **current playable loop** runs through the server path (see [AUTHORITY_PIVOT.md](AUTHORITY_PIVOT.md) slices **B–F**).
- **Constraints during pivot:** No new gameplay, no AI/LLM/realtime/auth/lobby/deployment in pivot slices; **no semantic change** when porting—[ACTIONS.md](ACTIONS.md) + existing tests are the contract; redesign only after parity.
- **Docs:** [AUTHORITY_PIVOT.md](AUTHORITY_PIVOT.md); updates to [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md), [CURRENT_ARCHITECTURE.md](CURRENT_ARCHITECTURE.md), [CLOUD_PLAY.md](CLOUD_PLAY.md), [CLOUD_API_V0.md](CLOUD_API_V0.md). **Slice A:** documentation only—**no** Godot or server code behavior change.

## 2026-05-14 — Phase **5.1.16i** — **hex-traced** **Line2D** **loops** (**continuous** border)

- **Decision:** Replace **per-segment** **`draw_line`** + **vertex** **`draw_circle`** **join** **dots** with **one** **closed** **`Line2D`** per **perimeter** **component** (**outer** owner stroke + **inner** indigo stroke). **Half-edges** are listed from **axial** **topology**; **loops** are **walked** by **graph** **adjacency** on **`world_corner_key`** (**layout**-fixed keys — **not** **MapCamera**). **Projection** and **stroke** **width** use **`MapCamera`** only **after** **loop** **order** is known. **Inner** corners use **averaged** **edge** **inward** directions in **presentation** space (same **intent** as prior **inset**).
- **Rationale:** **Tangent** **extend** + **small** **disks** still **read** as **rivets**; **true** **stroke** **joints** need a **continuous** path. This **loop** **trace** is **not** **screen-space** **sorting** — it is **deterministic** **half-edge** **chaining** in **hex** **space**, then **project**.

## 2026-05-14 — Phase **5.1.16i** — **local** **vertex** **join** disks (**round** **patches**)

- **Status:** **Superseded** by **hex-traced** **`Line2D`** **loops** entry above — historical note only.

## 2026-05-14 — Phase **5.1.16i** — **corner** **closure** (**tangent** **overdraw** tune)

- **Decision:** Increase **deterministic** **segment** **extension** (separate **outer** / **inner** **fractions**, **inner** **floor** vs **`outer_w`**) so **flat** **`draw_line`** **caps** meet at **~120°** hex **joints** without **dots** or **loop** **assembly**. **Axial** **perimeter** **identity** unchanged.
- **Rationale:** Prior **0.20×** **stroke** **extend** left **visible** **wedges**; **fix** is **local** **draw** **overdraw** only.

## 2026-05-14 — Phase **5.1.16i** visual polish — **inward** indigo + **no** round joints (**stable** segments unchanged)

- **Decision:** Keep **axial-only** perimeter **segment** topology and **two** **`draw_line`** passes per edge. **Remove** default **`draw_circle`** **joint** dots. **Inner** **indigo** line is **offset inward** in **presentation** space: **`normalize(to_presentation(hex_center) − midpoint(outer_segment))`**, clamp-scaled from **`outer_w`**. **Slightly** **extend** both strokes along edge tangent to hide **micro-gaps** (acceptable **overlap**). **Round** **debug** caps remain **opt-in** (`debug_draw_territory_endpoint_caps` / **`EOM_DEBUG_CITY_TERRITORY_CAPS`**).
- **Rationale:** Caps read as **rivets**; centered inner stroke read as **double-track**. **Per-edge** inward from the **local** **owner** hex center stays **deterministic** and does not rebuild **presentation-space** **loops** (no **pan**/**zoom** **topology** **risk**).

## 2026-05-14 — Phase **5.1.16i** bugfix — **stable segment** territory border (**no** presentation-space loops)

- **Correction:** Removed **fragile** **loop** / **polyline** / **presentation-snap** assembly that caused **zoom**- and **pan**-dependent **diagonal spokes** and **triangulation-like** artifacts. **Topology** is derived **only** in **axial** space from **`tiles_owned_by_city`**; **`MapCamera`** affects **projected** endpoints and **thickness** only.
- **Replacement:** Perimeter = **only** **per-hex-edge** **`draw_line`** segments (**later:** **inward-offset** inner stroke + **tangent** **extend**; **no** default round caps — see **5.1.16i visual polish** entry). **No** interior fill; **no** cached segment arrays across draws.
- **Layering unchanged:** **`CityTerritoryView`** remains **`z_index` 0** immediately **after** **`MapView`**, **below** cities / units / **TerrainForegroundView** / yields / nameplates.

## 2026-05-14 — Phase **5.1.16i** follow-up — **continuous** territory border (**loop assembly** + **2×** stroke)

- **Status:** **Superseded** by the **2026-05-14 5.1.16i bugfix** entry above — loop assembly caused **map-camera**-dependent artifacts and was **removed**.

## 2026-05-14 — Phase **5.1.16i** polish — **CityTerritoryView** layering + **Civ**-style border (**no fill**)

- **Decision:** **`CityTerritoryView`** (**`z_index` 0**, sibling **after** **`MapView`**) draws **only** a **union** **perimeter** — **no** translucent **tile** **fill**. **Two** **strokes**: **thick** **outer** **owner** **accent** + **thinner** **inner** **indigo** line **inset** toward the **owned** **hex** **center**. **`TileYieldOverlayView`**, **`TerrainForegroundView`**, **markers**, **nameplates** stay **above** the border so territory does not **occlude** **trees** / **units** / **yields**.
- **Rationale:** Fill **dims** large **empires**; prior **`z_index` 1** placement **read** **floating** **over** **sprites**. **Map-surface** ordering matches **Civ**-style **read**.

## 2026-05-14 — Phase 5.1.16i follow-up — **CityTerritoryView** visible in editor play

- **Decision:** Treat **`tiles_owned_by_city`** rows with **duck-typed** **`q` / `r`** only — remove **`is HexCoord`** guards that skipped **all** tiles in some **editor** runs (nothing drawn). Slightly **stronger** default **outline** / **fill**; optional **`@export`** + **`EOM_DEBUG_*`** env **log** / **high-contrast** **smoke**; **`SelectionController._refresh_city_territory_view()`**; **`TileYieldOverlayView`** included in **`MAP_LAYER_ORIGIN`** loop.
- **Rationale:** Headless tests constructed **`HexCoord`** literals; **runtime** **`Scenario`** copies still expose **`q` / `r`** but failed **global class** **`is`** checks, producing an **empty** overlay.

## 2026-05-14 — Phase 5.1.16i — **Selected** city territory visualization (presentation)

- **Decision:** Add **`CityTerritoryView`** (**`Node2D`**, **`MapCamera`**-anchored) that draws **only** when **`SelectionState`** has a **city**: **outer perimeter** of **`Scenario.tiles_owned_by_city`**, **owner** accent from **`UnitNameplateView.owner_nameplate_accent_color`**, **faint** **fill** + **slightly stronger** **center** treatment; **sibling order** **above** **`LightningTreeView`**, **below** **`TileYieldOverlayView`** so **yield** icons stay readable; **nameplates** unchanged above. **No** all-cities mode, **no** domain / **`FoundCity`** / yield / production / science changes.
- **Update (2026-05-14 polish):** **No** **fill**; **`z_index` 0** **after** **`MapView`** (under cities / units / **TerrainForegroundView** / **LightningTreeView** / yields); **two-stroke** **Civ**-style **border** — see **DECISION_LOG** entry **“5.1.16i polish”**.
- **Rationale:** **5.1.16g** territory is otherwise invisible; **Civ VI**-style **inspiration** — **readable** border, **not** a **HUD**-fixed overlay.
- **Follow-up:** Optional debug **all** **cities**; **population** / **worked** tiles (**5.1.16h**) remain **separate**.

## 2026-05-13 — Phase 5.1.16g.2 — **Fixture polish** (forest fragmentation + grass speckle; same island silhouette)

- **Decision:** **`PROTOTYPE_WOODS_HEXES`** / **`HexMap._proto_paint_land_terrain()`** **only**: **re-list** prototype **woods** so **no** decoration component **exceeds ~9** connected **PLAINS** hexes, with **more** isolates / thin patches; add **small** extra **plains** and **grassland·hills** accents on former **flat-grass** stretches. **Landmass** keys (**g.1** + extension list + **full** water ring), **scenario** starts, **CityYields** / **production** / **science** / **territory** rules **unchanged**.
- **Rationale:** Visually the prior corrected map still read as **compact forest blobs** and **over-smooth** grass; this pass keeps structural tests but pushes **hand-authored** **variegation** without a **layout** **rebuild**.
- **Follow-up:** Unchanged — **5.1.16h** population / **procedural** maps **un-steered**.

## 2026-05-13 — Phase 5.1.16g.2 — **Corrected** curated island expansion (g.1+extensions; grass-forward; full sea ring)

- **Decision:** **`HexMap.make_prototype_play_map()`** was **re-implemented** after review: keep **5.1.16g.1** **disk + strait + NW bay** **lineage**, expand with an **explicit axial extension list** (NE **tongue** / E **ridge** / SE **shelf**), **soft** R=**6** core **with corner thinning** (avoid a bland **bigger disk**), **grass-default** terrain with **hand-placed** plains / hill **fragments** only (no half-map **plains·hills** sweep), **`_proto_add_full_water_ring`** so **all** **land** periphery touches **WATER** on the **finite** map (true **island** read), and **`PROTOTYPE_WOODS_HEXES`** re-tuned for **multi-cluster** **PLAINS** **woods** on **dry** land (including fixed **E/NE** **bridge** hexes so list coords are never halo-**WATER**). **`make_prototype_play_scenario()`** unchanged from prior **5.1.16g.2** attempt: **P0** **`(0,0)`** / **`(1,0)`**, **P1** **`(9,5)`**, **`lightning_tree_hex`** **`(3,0)`**; **`make_tiny_test_map()`** unchanged.
- **Rationale:** The first **5.1.16g.2** pass read as a **formula banana** with **plains·hills** **monotony** and **incomplete** **water** enclosure; this slice **restores** **curated** **subregions**, **mixed** **grassland**, and a **full** **coastal** shell while staying **deterministic** and **fixture-only**.
- **Follow-up:** **Fog-of-war**, **workers**, **procedural** maps — **unchanged** / **un-steered**.

## 2026-05-13 — Phase 5.1.16g.1 — Curated Ancient prototype map replaces formula play disk

- **Decision:** **`HexMap.make_prototype_play_map()`** is now a **fixed hand-authored** **island / micro-continent** (west **lake strait** keeping **`(-1,0)`** **WATER**, **NW bay** bite, **east peninsula**, **PLAINS/GRASSLAND** paints, **HILLS** bands, **water halo** to **axial distance 8**, **`PrototypeTerrainFeatures`** **woods** on **PLAINS** only). It **replaces** the prior **R=7** **169-cell** **sector disk** as the **playtest** fixture — **not** a general map generator; **`make_tiny_test_map()`** is **unchanged**. **`make_prototype_play_scenario()`** moves the **P1** **settler** to **`(-3,4)`** so **radius-1** **territory** does not start **blocking** sensible expansion from **`(0,0)`**.
- **Rationale:** Support a **small Ancient-era mini-game** layout (capital candidate, food / hill / coastal / frontier pockets, meaningful **yield overlay**) without touching **economy** rules or **terrain** scope.
- **Follow-up:** **Population / worked tiles** remain **5.1.16h**; optional future **map authoring** tools stay **out of scope** until steered.

## 2026-05-13 — Phase 5.1.16g — City territory foundation (`owned_tiles`)

- **Decision:** **`City.owned_tiles`** (**`Array[HexCoord]`**, **center first**) persists city territory. **`FoundCity`** claims **center** plus all **on-map** hexes at hex distance **1** (including **WATER**); ring tiles already owned by another city are **skipped**; founding on **any** tile in another city’s territory returns **`tile_already_owned`**. **`Scenario`** asserts each city **owns its center**, every owned tile **exists on the map**, and **no** tile is owned by two cities; adds **`tile_owner_city_id`**, **`city_owning_tile`**, **`tile_is_owned`**, **`tiles_owned_by_city`**. **`ProductionTick`**, **`ProductionDelivery`**, and **`SetCityProduction`** forward **`owned_tiles`** when rebuilding **`City`**. **`CityYields.city_total_yield`** is **unchanged** — it still sums **only** **city-center** + **buildings**; **`test_city_yields`** regression holds extra **owned** land tiles to prove ring yields are **not** included (**worked tiles** → **5.1.16h**).
- **Rationale:** Worked tiles must be chosen from **declared** city territory, not an implicit radius; coastal ownership can include water before fishing systems exist (**v0** water yields remain empty in **`CityYields.raw_terrain_yield`**).

## 2026-05-12 — Phase 5.1.16f — Map-anchored **TileYieldOverlayView** + **Yields** toggle

- **Decision:** **`TileYieldOverlayView`** (**`Node2D`**, **`z_index` 1**) draws prototype yield icons from **`CityYields`** only (**`city_total_yield`** on city hexes, **`raw_terrain_yield`** elsewhere); icon size scales with **`MapCamera.perspective_scale_at`**. **Default OFF**; **`HudCanvas`** **`Yields`** **`CheckButton`** and **`KEY_Y`** stay in sync via **`YieldOverlayToggle`** (keyboard updates **`CheckButton`** with **`set_pressed_no_signal`**). **No** HUD-fixed overlay; **no** domain / **ProductionTick** / **ScienceTick** changes; letter fallback when icon PNGs are missing.
- **Rationale:** Visually inspect **v0** yields on the map before population / worked tiles; complements **5.1.16e** panel summary.
- **Follow-up (same phase, presentation polish):** Enlarged overlay icons (**~2×** prior nominal size, named **`YIELD_ICON_*`** constants in **`tile_yield_overlay_view.gd`**; **`compute_icon_metrics`** only) — still **map-anchored**, no rule changes.
- **Follow-up (filtering):** **`TileYieldOverlayView`** aligns with marker rendering: **`TEXTURE_FILTER_LINEAR_WITH_MIPMAPS`** plus **`yield_icons`** **`.import`** **`mipmaps/generate=true`** (same as **`map_markers/`**) — fixes pixelated minification without per-frame outlines or shaders.

## 2026-05-12 — Phase 5.1.16e — **CityProductionPanel** **CityYields** visibility

- **Decision:** **`CityProductionPanel.compute_view_model`** adds **`yields`** / **`yields_line`** from **`CityYields.city_total_yield(scenario, city)`** (read-only); **`refresh()`** shows a single **Yields:** summary line. **No** terrain logic in the panel; **no** **`ProductionTick`** / **`ScienceTick`** from UI. Opponent city selection still shows yields for transparency.
- **Rationale:** **5.1.16c–d** economy affects play; players need an in-game read of **Food** / **Production** / **Science** / **Coin** before population / worked tiles.

## 2026-05-12 — Phase 5.1.16d — **ProductionTick** uses **`CityYields`** **production**

- **Decision:** **`ProductionTick.apply_for_player`** advances **`produce_unit`** **`progress`** by **`CityYields.city_total_yield(scenario, city)["production"]`** each eligible **end_turn** (no duplicated terrain tables in **`production_tick.gd`**). **`Palace`** contributes **science**/**coin** only — **not** **production**. If **production** ≤ **0**, the city is **not** ticked that turn. **`ProductionDelivery`** unchanged aside from consuming the new **progress** curve.
- **Rationale:** **Founding** location and **v0** **city-center** / **woods** rules affect **unit** **production** pacing, aligned with **`CityYields`** as single source of truth.

## 2026-05-12 — Phase 5.1.16c — Domain city yields + prototype woods overlay

- **Decision:** **`HexMap`** carries a **shallow-copied** **`woods`** **`Dictionary`** (axial **`Vector2i` → true**) populated for **`make_prototype_play_map`** from **`PrototypeTerrainFeatures.prototype_woods_set()`** — the **same** coordinate list as the historical presentation-only forest decoration list. **`CityYields`** (domain-only, **no** presentation imports) defines **v0** **`food` / `production` / `science` / `coin`** vectors from **terrain**, **woods**, **city-center** minimums, and **`building_id` `palace`**; **`ScienceTick.apply_for_player`** uses **`CityYields.science_for_player`** instead of a flat **per-city constant**. **`City`** gains **`is_capital`** and **`building_ids`**; **`FoundCity`** marks a player’s **first** founded city as capital with **`["palace"]`**; **`ProductionTick`**, **`ProductionDelivery`**, and **`SetCityProduction`** copy these fields when rebuilding **`City`** rows. **`PlainsForestScript`** **aliases** **`PrototypeTerrainFeatures.PROTOTYPE_WOODS_HEXES`** for the prototype overlay.
- **Rationale:** Single source of truth for prototype **woods** in domain rules and yields; **Palace** science matches the player-guide intent; presentation stays a thin re-export.

## 2026-05-12 — Player guide: Early City Economy (intended model)

- **Decision:** Document the **intended** early city economy in **player-facing** HTML (**[player/city-economy.html](player/city-economy.html)**): **v0** worked-tile yields (**Food** / **Production** / **Coin**; no raw-terrain **Science** in that table), **city center** normalization (**Food** ≥ 2, **Production** ≥ 1, **Coin** 0, **Science** 0 from that rule), **capital** + **Palace** **+1 Science** and **+1 Coin** (no Palace **Production** in this tutorial), **Coin** as the early generic economic yield with era-flexible **flavor**, and the principle that **science** starts from institutions (**Palace**) rather than every new city automatically acting as a full second research source from turn one. **Future systems** section ties to workers, improvements, **Stone Tools**, etc.
- **Rationale:** Shared vocabulary for testers; **documentation-only** slice (no gameplay change in this task).

## 2026-05-12 — Phase 5.1.15e — Shared city/unit hex: banner placement vs layering correction

- **Decision:** Revert **5.1.15d**’s **below-marker** city banner offset; keep the banner in the **normal above-marker** band so it stays visually **attached** to the city. **Layering:** **`CityNameplateView`** (**`z_index` 2**) cannot sit **under** unit markers drawn inside **`TerrainForegroundView`** (**1**), so when a **unit** shares the city hex, **`TerrainForegroundView`** draws **`CityNameplateView.draw_city_banner_on_canvas_item`** **after** **`draw_city_marker_at`** and **before** **`draw_unit_marker_at`** (depth-merge + pass 2). **`CityNameplateView`** skips that city’s banner when **`terrain_foreground_view`** is wired (**[main.gd](../game/main.gd)**). **`UnitNameplateView`** remains topmost (**`main.tscn`** sibling order unchanged). Default-off: **`TerrainForegroundView.debug_log_shared_hex_layer_order`** / **`EOM_DEBUG_SHARED_HEX_LAYER_ORDER`**.
- **Rationale:** Matches Civ-like **unit-over-label** overlap on the same tile without a detached banner; presentation-only.

## 2026-05-12 — Phase 5.1.15d — Shared city/unit hex: city banner below marker (**superseded by 5.1.15e**)

- **Decision:** **Diagnose-first:** **city-before-unit** marker order in **`TerrainForegroundView`** was already sufficient for readable unit PNGs in play. The visible bug was **`CityNameplateView`** shared-hex banner geometry: a small **x/y** offset still overlapped the **warrior** raster. **5.1.15d** places the city **banner below** the **city marker quad** when **`units_at(city.position)`** is non-empty (**`marker_bottom` + `CITY_BANNER_SHARED_UNIT_BELOW_GAP_PX`**, centered on **anchor** **x**). Default-off diagnostics: **`CityNameplateView.debug_log_shared_hex_banner`**, **`TerrainForegroundView.debug_log_shared_hex_marker_order`** (plus env **`EOM_DEBUG_*`** aliases).
- **Rationale:** Deterministic, presentation-only readability without moving units, changing selection, or reordering **`main.tscn`**.

## 2026-05-10 — Phase 5.1.15c — Shared city/unit hex marker and banner readability

- **Decision:** In **`TerrainForegroundView`** depth-merge, **`_fg_depth_merge_item_lt`** treats **same-hex** **city+unit** marker pairs **before** **sy/sx** comparisons so **microfloat** **`to_layout`** noise cannot paint **units** **behind** **city** art (defensive). Shared-hex **banner** readability is handled by **5.1.15e** (**TFV**-hosted banner under **unit** marker, normal above-marker geometry).

## 2026-05-10 — Phase 5.1.15b — City banner placement + unit-over-city nameplate layering

- **Decision:** Tighten city-banner **vertical gap** and raise **`CITY_BANNER_FONT_SIZE`** (presentation only). Reorder [main.tscn](../game/main.tscn) so **`CityNameplateView`** is **before** **`UnitNameplateView`** at the same **`z_index`**, so **unit** nameplates draw **on top** on **shared** city/unit hexes—**no** domain or selection changes.
- **Rationale:** Matches Civ-like expectation that the **active unit** remains readable; avoids per-hex special cases.

## 2026-05-10 — Phase 5.1.15 — City names (domain) + map banners (presentation)

- **Decision:** **`City.city_name`** is **domain state**, set deterministically by **`FoundCity`** (**`Capital`** for a player’s first city, then **`Settlement 2`**, **`Settlement 3`**, …); engine/production paths that rebuild **`City`** copy **`city_name`** forward. **Map banners** are **presentation-only** (**`CityNameplateView`**), reuse **`UnitNameplateView`** owner-accent logic, and fall back to **`City <id>`** only when **`city_name`** is empty (tests / legacy fixtures).
- **Rationale:** Readable capitals on the prototype map without economy/save work; names are available for future **HUD**, **save**, and **capital** features.

## 2026-05-10 — Phase 5.1.14 — SciencePanel locked-science prerequisite hints

- **Decision:** Surface **locked** sciences in the **same** **`SciencePanel`** as a **compact** prerequisite hint list (**`Requires:`** with **missing** prereqs only), using **`ScienceAvailability.locked_for`** order and **`ProgressDefinitions.prerequisites`** — **not** a tech-tree canvas, dependency arrows, research queue, or tooltip system.
- **Rationale:** Players can see **what exists next** and **why** it is blocked without **`LegalActions`** / **AI** changes or a full tree UI.

## 2026-05-10 — Phase 5.1.13 — Minimal science selection HUD (`SciencePanel`)

- **Decision:** The **first** in-run **science UI** is a **compact** **`HudCanvas`** **`SciencePanel`** — **not** a tech-tree canvas. It shows **effective** research (same rules as **`ScienceTick`** for display), **per-science** progress from **`ProgressState`**, and **available** rows from **`ScienceAvailability.available_for`**; buttons call **`SetCurrentResearch`** through **`GameState.try_apply`** only.
- **Decision:** **`SciencePanel`** may **`preload`** **`ProgressDefinitions`** for **`display_name`** / **`cost`** on this panel only; **Discovery** / **Science completed** popups stay **log-driven** without **`ProgressDefinitions`** imports.
- **Rationale:** Makes **5.1.12c** research pinning **discoverable** without **`LegalActions`**, **AI**, or **save/load** work.

## 2026-05-10 — Phase 5.1.12d — Settler baseline + Controlled Fire reward bundle

- **Decision:** **`ProgressState.with_default_unlocks_for_players`** unlocks **`city_project` / `produce_unit:warrior`** and **`produce_unit:settler`** for every initial player — **Train Settler** is **not** a **Controlled Fire** reward.
- **Decision:** **`controlled_fire`** **`concrete_unlocks`** / **`systemic_effects`** are the **hearth / camp / survival** metadata **bundle** only (**no** **`produce_unit:settler`** row); mechanics for **`hearth`**, **`camp_clearing`**, and modifiers stay **deferred**.
- **Decision:** **`ScienceCompletedPopup`** shows **Controlled Fire** curated copy when **`science_completed`** has **no** **`city_project`** **Train** lines (**Phase 5.1.12d**); **`DiscoveryPopup`** for **`complete_progress`** remains **train-line-gated** (real **Controlled Fire** **`complete_progress`** logs may **hide** it when the unlock delta is metadata-only).

## 2026-05-10 — Phase 5.1.12c — current_research_id + SetCurrentResearch + ScienceTick routing

- **Decision:** **Explicit** research target is stored as **`ProgressState.current_research_id`** per owner (**`""`** = **auto-target**); **`ScienceAvailability`** remains the **only** source of **which** sciences are available — **no** cached availability list on state.
- **Decision:** **`ScienceTick.apply_for_player`** uses **explicit** id when **set** **and** still **available**; otherwise **first** **`ScienceAvailability.available_for`**; emits **`science_no_target`** when **no** research remains.
- **Decision:** **Lightning-tree** **`science_bonus`** and associated **`controlled_fire`** **`science_progress`** / completion stay **hard-wired** to **`controlled_fire`**, **independent** of **`current_research_id`** (discovery bonuses may “jump” a different lane than the city-yield target).
- **Rationale:** Players (or future UI) can **pin** a legal science while **map bonuses** keep **story-consistent** **controlled_fire** feedback.
- **Superseded (2026-06-11):** **5.1.12c** auto-target used alphabetical **`available_for`**; now follows **`ProgressDefinitions.ids()`** tree order (see **2026-06-11** decision above).

## 2026-05-10 — Phase 5.1.12b — ProgressDefinitions cost/prerequisites + ScienceAvailability

- **Decision:** **`cost`** and **`prerequisites`** are **canonical** on **`ProgressDefinitions`** science rows; **availability** (**what can be researched / completed next**) is **computed** from **`completed_progress_ids`** via **`ScienceAvailability`**, not duplicated on **`ProgressState`**.
- **Decision:** **`CompleteProgress`** (explicit player/debug completion) **validates prerequisites** for sciences and returns **`prerequisites_not_met`** when the DAG requires earlier sciences first.
- **Decision:** **`ScienceTick`** uses **`ProgressDefinitions.cost`** for log **`cost`** fields on **routed** targets (**5.1.12b**); **5.1.12c** replaces the **single hardcoded** tick target with **explicit** / **auto** routing (see **5.1.12c** decision block).
- **Rationale:** Unlocks the **19-science** Ancient slice in data while keeping the **playable** single-target loop stable through **5.1.12c** targeting work.
- **Caveat:** **`ProgressUnlockResolver`** does not re-check prerequisites (validation is **`CompleteProgress`** / future **`SetCurrentResearch`**); illegal completion paths must not bypass **`try_apply`**.

## 2026-05-10 — Phase 5.1.12a — Ancient science tree documentation checkpoint

- **Decision:** **Sciences** are **bundles** (`concrete_unlocks` / `systemic_effects`); **Controlled Fire** **stops being a Settler gate** ( **`produce_unit:settler`** drops from **`controlled_fire`** unlocks in **5.1.12d** ).
- **Decision:** **Settler** is **baseline from turn 1**, implemented in **5.1.12d** via **default `ProgressState` unlocks** (`city_project` / **`produce_unit:settler`**).
- **Decision:** **`cost`** + **`prerequisites`** extend **`ProgressDefinitions`**; **no** new **`ScienceDefinitions`** registry.
- **Decision:** **Textile Work** is unlocked by **Foraging Systems** to avoid a **Column 2** science with **no** inbound dependency in the Ancient tree.
- **Rationale:** Locks a **19-science** DAG, **costs**, targeting contracts, and **Settler** / **survival-tech** split before **5.1.12b–d** code.
- **Caveat:** **5.1.12a** is **docs-only**; behavior and tests change in **5.1.12b**–**d**.

## 2026-05-10 — Phase 5.1.11 — Code-drawn unit nameplates

- **Decision:** Add **`UnitNameplateView`** — **presentation-only** banners (unit label + muted owner accent) drawn **above** markers in **`_draw`**, **no** new PNGs, **no** **`Control`** / hit-test surface. Serves as **medium-term** unit-type clarity until unique marker art exists for every **`type_id`**.
- **Rationale:** Readable **Warrior** / **Settler** (and future types) labels reduce reliance on silhouette-only icons during the parchment prototype; **HudCanvas** remains the exclusive modal/panel layer (**`CanvasLayer` 16**).
- **Caveat:** Nameplate **`z_index` 2** must stay **below** **`HudCanvas`**; dense stacks of units can overlap labels visually.

## 2026-05-10 — Phase 5.1.10 — Discovery vs science-completed popups

- **Decision:** **`ScienceCompletedPopup`** remains the vocabulary for **`science_completed`** (automatic **`controlled_fire`** finish). **`DiscoveryPopup`** also handles **optional** **`science_bonus`** rows (**Phase 5.1.10:** **`bonus_id: lightning_scarred_tree`**) for one-time observation **feedback** — curated narrative + **`practical_line`** from log fields, **no** rule application in presentation. When **`science_bonus`** and **`science_completed`** appear in the **same** post-apply log slice, **show **`DiscoveryPopup`** first**, then **`ScienceCompletedPopup`** after **OK** (no simultaneous modals).
- **Rationale:** Players need to **see** that the landmark granted bonus progress; **`science_progress`** lines alone are easy to miss. Reusing **`DiscoveryPopup`** keeps “you noticed something” distinct from “science finished.”
- **Caveat:** Only **`lightning_scarred_tree`** is wired; other future bonuses would add **`compute_view_model`** cases or stay hidden.

## 2026-05-10 — Phase 5.1.8c — Lightning tree placement + stump scale

- **Decision:** **`make_prototype_play_scenario`** **`lightning_tree_hex`** moves from **`(3, -3)`** (**inside** the **prototype forest-cluster** decoration) to **`(3, 0)`** — **GRASSLAND** **FLAT**, **not** in **`PROTOTYPE_FOREST_DECORATION_HEXES`**, **hex distance ≥ 2** from all **starting unit** hexes so observation still requires a short move. **`LightningTreeView.STUMP_HEIGHT_HEX_FRAC`** reduced to **~0.50** (~half prior visual height). **`plains_forest_decoration.gd`** adds **`is_prototype_foreground_forest_hex(q,r)`** as the single predicate for “forest overlay cell” (wraps the existing prototype list — **not** a gameplay feature registry).
- **Rationale:** Manual play showed the stump **too large** and sitting under **foreground forest** art; design intent is an **open** landmark on **PLAINS/GRASSLAND** as **rendered**, not only by base **HexMap** tag under overlay.
- **Caveat:** **`is_prototype_foreground_forest_hex`** is **prototype-only** and tied to the hand-maintained cluster list.

## 2026-05-10 — Phase 5.1.8b follow-up — LightningTreeView visibility (layering)

- **Decision:** Move **`LightningTreeView`** **after** **`TerrainForegroundView`** in [main.tscn](../game/main.tscn) and set **`z_index = 1`** (with TFV) so it draws **on top of** the forest overlay. Earlier **`z_index = 0` placement** left the stump **fully covered** by **TFV** in play. **Chroma** narrowed to **bright magenta** only; removed **near-black** global key that could erase **bark/shadow**; optional **unkeyed** fallback when a bad key wipes the art.
- **Rationale:** Prototype landmark must be **seen** before the player visits the hex; **TFV** is intentionally above **`MapView`**/marker shells.
- **Caveat:** Stump may draw **above** **TFV-embedded** city/unit markers on that tile (acceptable trade until a single-pass interleave exists).

## 2026-05-09 — Phase 5.1.8b — Lightning tree HUD + `scarred_tree_stump.png` marker

- **Decision:** Add **`LightningTreeView`** (**`Node2D`**) and **`DiscoveryActionPanel`** (**`HudCanvas`**). The stump uses **`res://assets/prototype/terrain/scarred_tree_stump.png`** loaded via **`Image.load`** into an **`ImageTexture`**, with **magenta** and **near-black matte** pixels keyed transparent at runtime (**prototype landmark** only — **not** a resource catalogue, weather sim, or generalized art pipeline). **`DiscoveryActionPanel`** uses **`ProgressCandidateFilter`** and submits the same **`CompleteProgress`** **`try_apply`** as **`KEY_H`**; on accept it triggers **`DiscoveryPopup.maybe_show_for_log_index`** like **`KEY_G`/`KEY_H`**.
- **Rationale:** **5.1.8a** made **`controlled_fire`** depend on **observing** the optional map cell; players need a **visible landmark** on the prototype map and a **HUD** affordance besides the debug shortcut.
- **Caveat:** **Chroma** tolerances are tuned for this PNG; replacing the art may require retuning or switching to **true alpha**.

## 2026-05-09 — Phase 5.1.8a — Lightning-Scarred Tree observation (`controlled_fire` detector)

- **Decision:** Add optional **`Scenario.lightning_tree_hex`** (**nullable**, **untyped** ctor parameter) carried through **`MoveUnit`**, **`FoundCity`**, **`SetCityProduction`**, **`ProductionTick`**, and **`ProductionDelivery`** **`Scenario`** rebuilds. **`make_prototype_play_scenario`** sets a deterministic axial cell (**Phase 5.1.8c:** **`(3, 0)`** open **GRASSLAND**; earlier **`(3, -3)`** superseded); **`make_tiny_test_scenario`** keeps **`null`**. **`ProgressDetector`** no longer uses **found_city** for **`controlled_fire`**; it requires **`lightning_tree_hex != null`** and an **accepted `move_unit`** log entry for the player whose **`to`** is **on or adjacent** to the tree. **No** new actions, **no** log shape change, **no** **`try_apply`** contract change, **no** presentation.

- **Rationale:** **Prototype play** should gate **`controlled_fire`** on a **visible map interaction** (observation **via movement**), not on founding alone. This is a **single-cell landmark**, **not** a weather system, wildfire sim, resource catalogue, or random event layer.

- **Caveat:** **HEADLESS** / **tiny** tests keep **`lightning_tree_hex == null`** unless a test **opts in**; **`KEY_H`** only applies **`controlled_fire`** after the new observation rule is satisfied.

## 2026-05-09 — Phase 5.1.7 — Discovery unlock popup (HudCanvas)

- **Decision:** Add **[discovery_popup.gd](../game/presentation/discovery_popup.gd)** under **`HudCanvas`**: after **accepted** **`CompleteProgress`** from **`SelectionController`** (**`KEY_G`** / **`KEY_H`** only), **`maybe_show_for_log_index(int(try_apply["index"]))`** loads **`game_state.log.get_entry(index)`** and shows a **dismissible** panel when **`compute_view_model`** sees **`complete_progress`** with at least one **5.1.6-equivalent** **`city_project` / `produce_unit:*`** unlock; **`compute_view_model(log_entry)`** takes an **untyped** parameter so **`null`** and non-**`Dictionary`** inputs return **`visible: false`** without coercion errors, and **hidden** view models **do not** mutate existing popup visibility (**no** queue). **`controlled_fire`** uses fixed title (**`Discovery completed`**), heading, body, and **Unlocked:** bullets; other **`progress_id`** values with visible train unlocks use a **generic** body/heading. **No** domain / registry / **`LogView`** / production-panel / turn-controller edits.

- **Rationale:** **5.1.6** log lines are **debug-adjacent**; a short **HUD** acknowledgment makes **Train Settler**-class unlocks legible without reading the tail log.

- **Caveat:** Only **manual** **`KEY_G`** / **`KEY_H`** paths trigger the hook; other **`try_apply`** sites stay unchanged this phase.

## 2026-05-09 — Phase 5.1.6 — Unlock feedback cue (LogView)

- **Decision:** **[log_view.gd](../game/presentation/log_view.gd)** `format_entry` for **`complete_progress`** prints **`[<i>] P<p> <Humanized progress_id> completed`**, then one line per eligible unlock: **`       Unlocked: Train <Suffix>`** — **exactly seven ASCII spaces** before **`Unlocked`**. Only **`unlocked_targets`** rows with **`target_type` `city_project`** and **`target_id`** starting **`produce_unit:`** participate; **`buildings`**, **`modifiers`**, etc. stay hidden in this slice. String humanization only — **no** **`ProgressDefinitions`** / registry reads; **no** action log schema change.

- **Rationale:** **5.1.0–5.1.3** loop is playable; players need a **visible** cue when **Train Settler** becomes legal without popups or city-panel churn.

- **Caveat:** **`MAX_ENTRIES`** still counts **log entries**, not wrapped lines; **`complete_progress`** can add multiple visible lines per entry.

## 2026-05-09 — Phase 5.1.5 — City production panel polish

Decision:

- Present **`CityProductionPanel`** as a restrained **`PanelContainer`** with **StyleBoxFlat** (parchment tone, border, light corner radius, subtle shadow), **HSeparator** section breaks, **theme** font sizes/colors on **Labels** / **Buttons**, and clearer **view-model** strings (**City**, **#id · Owner**, **Producing:** / **Ready:** / **No active project**, **Available production**, empty **busy** vs **no projects** lines). **`compute_view_model`** still drives options from **`LegalActions`** only; **`call_deferred("refresh")`** after button **`try_apply`** unchanged.

Rationale:

- **5.1.4** functionally complete; **playtest** readability benefits from hierarchy and muted strategy-HUD feel **without** art imports or gameplay edits.

Caveat:

- **Multi-line** status may grow with future project types; panel width is **viewport-anchored** in **main.tscn**.

## 2026-05-09 — Phase 5.1.4b — Shared city / own-unit hex click cycling

Decision:

- When the hex under the cursor contains **both** the **selected** city (lowest **`city.id`** hit) **and** **at least one unit owned by** **`turn_state.current_player_id()`**, **`SelectionController`** alternates on **repeated left clicks** on **that** **(q,r)**: **city** → **unit** (**lowest unit id** on the tile) → **city** → …**. **Implementation:** pure helper **`plan_shared_hex_pick`** + **instance** **track** **`(q,r)`** + **`phase`**, reset when the player clicks another hex, clears selection, moves successfully, or picks a unit on a **non-city** tile.

Rationale:

- **Phase 5.1.4** routed **city** pick **before** **unit** pick so the **CityProductionPanel** was reachable; that made **own units** on the **city** hex **unselectable**. **Cycling** preserves **first** click = **city** / **panel**, **second** = **unit**, without new HUD or domain changes.

Caveat:

- Multiple **own** units on one city hex always use the **same** **lowest-id** target on the **unit** step (**no** per-hex **unit** round-robin yet).

## 2026-05-09 — TerrainForegroundView symbol-grid merge — city/unit sort keys

Decision:

- In **`_fg_draw_depth_merged_forest_symbol_grid_and_units`**, **merge list entries** for **cities** and **units** use **`cam.to_layout(cam.to_presentation(hex_center_world))`** as **`sy`/`sx`**, not **`city_effective_depth_presentation`** / **`unit_effective_depth_presentation`**. **`draw_city_marker_at`** / **`draw_unit_marker_at`** still receive **anchors** and **scale** as before; only **interleave order** vs **forest symbols** changes.

Rationale:

- **Effective-depth** presentation points differ on the **same hex**, so **`ty`** tie-break never ran and **cities** could **paint after** **units** in the merge pass, **hiding warriors** (including **starting** units on **city** tiles). **Hex-center** keys align **same-tile** **`sy`/`sx`** so **`ty` 1 < 2** draws **units on top**.

Caveat:

- **Forest** symbol **interleaving** vs **city/unit** on **adjacent** hexes now keys off **hex-center** depth in **merge mode** (not sprite foot/bottom); **TFV** remains **visual-only**.

## 2026-05-09 — Phase 5.1.4 bugfix — City panel input + pick order

Decision:

- Move **`CityProductionPanel`** under **`HudCanvas`** (**`CanvasLayer`**) with **top-right anchors**; **`refresh()`** sets **`mouse_filter`** to **`IGNORE`** when hidden and **`STOP`** when visible. Run **city** hex hit-test **before** **unit** hex hit-test so a **unit** on the **city tile** does not block **`select_city`**.

Rationale:

- **Manual smoke:** map clicks are **`_unhandled_input`** on **`SelectionController`**; a **`Control`** using **`MOUSE_FILTER_STOP`** must not sit in the **Node2D** root in a way that **starves** that path, and **hidden** panels must **not** steal input. **Pick order** matches **city management** expectations on **shared** tiles.

Caveat:

- **Clicking** a **hex** that has **both** a **city** and a **unit** now **prefers** the **city** (panel); select the **unit** via a **hex** that contains **only** that **unit** (or clear the **city** focus first).

## 2026-05-09 — Phase 5.1.4 — Minimal city production panel

Decision:

- Add **`CityProductionPanel`** (**`VBoxContainer`**, **`LegalActions`**-driven buttons only, **`try_apply`** on press) and **`SelectionState.city_id`** with **city** hex pick after **unit** pick; **`EndTurnController`** / **`AITurnController`** use **`selection.clear_unit()`** on accept so **city** focus survives **`EndTurn`**; panel hides when **`scenario.city_by_id`** is missing.

Rationale:

- Smallest **HUD** slice so players see **production** status and legal **SetCityProduction** targets without a second rules engine; **click-through** blocked via **`MOUSE_FILTER_STOP`**.

Caveat:

- **No** registry/EffectiveRules reads in the panel; **no** clear-production UI; labels are **substring** titles from **`project_id`**, not **`CityProjectDefinitions`** display names.

## 2026-05-09 — Phase 5.1.3 — Settler production and delivery proof

Decision:

- Ship **`game/domain/tests/test_settler_production_flow.gd`** only: **`GameState.try_apply`** path from **`FoundCity`**, **`CompleteProgress(controlled_fire)`**, **`SetCityProduction(produce_unit:settler)`**, **`EndTurn`** cadence for **`ProductionTick`** / **`ProductionDelivery`**, then **`MoveUnit`** and **`FoundCity`** with the delivered settler. **No** changes to **`production_tick.gd`**, **`production_delivery.gd`**, **`game_state.gd`**, content, or actions.

Rationale:

- Confirms **5.1.2** wiring against the **existing** generic **`produces_unit_type`** resolution; keeps the slice proof-only and regression-safe.

Caveat:

- Test-only slice; does not change AI, UI, or auto-apply.

## 2026-05-09 — Phase 5.1.2 — Settler city project + controlled_fire unlock

Decision:

- Mint **`produce_unit:settler`** in **`CityProjectDefinitions`**, add **`city_project` / produce_unit:settler** to **`controlled_fire`** **`concrete_unlocks`**, expose **`PROJECT_ID_PRODUCE_UNIT_SETTLER`**, and have **`LegalActions`** enumerate warrior then settler through existing **`EffectiveRules`** and **`ProgressState`** gates. **`GameState.try_apply`** already returns **`project_not_unlocked`** for locked **`SetCityProduction`**; **5.1.2** does not change that branch.

Rationale:

- Smallest slice that makes the planned v0 second project playable after **`controlled_fire`** without schema bumps, UI, AI policy changes, or **`ProgressUnlockResolver`** code changes (data-only unlock row).

Caveat:

- **`LegalActions`** uses an explicit **`[warrior, settler]`** candidate list keyed on **`SetCityProduction`** constants; broader registry-driven enumeration remains a future slice. No **`ProductionDelivery`** regression test for settler in **5.1.2**.

## 2026-05-09 — Phase 5.1.1 — EffectiveRules façade + LegalActions read path

Decision:

- Ship minimal **`EffectiveRules`** ([`effective_rules.gd`](../game/domain/effective_rules.gd)) and route **one** read through **`LegalActions.for_current_player`**: **`is_city_project_supported`** before warrior **`SetCityProduction`** enumeration; optional injectable façade for tests; baseline matches **`CityProjectDefinitions`**.

Rationale:

- Establishes the **read boundary** from **Phase 5.0a** in code without changing default behavior; keeps validation and progress gating order intact.

Caveat:

- **5.1.1** introduced the façade and warrior-first enumeration; **5.1.2** adds settler when supported and unlocked. **AllTrue**-style fakes still prove the support gate does not bypass **`validate`** for enumerated ids.

## 2026-05-09 — Phase 5.1 — Ancient mini-game embryo umbrella

Decision:

- **Phase 5.1** owns the **curated** Ancient mini-game embryo: **EffectiveRules** first-read wiring, **second city project** after knowledge unlock, **no** generated worlds in v0. See [PHASE_PLAN.md](PHASE_PLAN.md).

Rationale:

- Separates **strategic-dynamics** growth from **2.x** loop freeze documentation without restarting terrain or presentation architecture.

Caveat:

- Subphases **5.1.1+** implement incrementally; this entry is **steering** only.

## 2026-05-09 — Phase 5.1.0 — embryo intent + content shortlist (docs-only)

Decision:

- **5.1.0** ships **documentation only** in six owner files; **no** code, registry, action, or presentation changes.

Rationale:

- Locks **v0 loop intent** and **deferrals** before the first **EffectiveRules** code slice.

Caveat:

- Headless test count must stay unchanged (regression-only).

## 2026-05-09 — Phase 5.1.0 — planned v0 unlock `produce_unit:settler`; minting deferred

Decision:

- Steering may name **`produce_unit:settler`** as the **planned** future v0 **city project** unlock target (settler-class production). **5.1.0** **does not** implement, register, validate, or **mint** that id in **`CityProjectDefinitions`** or elsewhere — that happens in a **later** code slice. See [PROGRESSION_MODEL.md](PROGRESSION_MODEL.md), [CORE_LOOP.md](CORE_LOOP.md).

Rationale:

- Human-readable planning without premature registry churn or **`LegalActions`** surface expansion in a docs-only gate.

Caveat:

- Final id string remains subject to the same **[CONTENT_MODEL.md](CONTENT_MODEL.md)** id discipline when implemented.

## 2026-05-09 — Phase 5.1.0 — EffectiveRules first-read pattern documented

Decision:

- First **5.1.x** code slice introduces a thin **`EffectiveRules`** façade and migrates **one** existing registry read; further reads migrate in small follow-ons. See [CONTENT_MODEL.md](CONTENT_MODEL.md).

Rationale:

- Satisfies **Phase 5.0a** runtime boundary intent without a monolithic rewrite.

Caveat:

- **`EffectiveRules`** owns **no** authoring tables in v0; curated baseline registries remain providers.

## 2026-05-09 — Phase 5.1.0 — no expansion of 5.0a future systems; deferrals explicit

Decision:

- **5.1.0** does **not** expand LLM, generator, save/load, cloud, or networking design **beyond Phase 5.0a**; focus stays on the **curated** embryo. **Deferred:** dedicated per-city **science yield** stat, detector **auto-apply**, second science row, generated worlds. See [PHASE_PLAN.md](PHASE_PLAN.md), [CITIES.md](CITIES.md).

Rationale:

- Prevents scope bleed from embryo work into infrastructure not yet in implementation scope.

Caveat:

- Future slices add features only when explicitly steered.

## 2026-05-09 — Phase 5.0a — RuleSet / EffectiveRules as runtime content boundary

Decision:

- **RuleSet** (canonical match snapshot) + **EffectiveRules** (validated / compiled view) are adopted as the **runtime content boundary** once implemented; **definitions / registries** remain **inputs**, not direct gameplay oracles. See [CONTENT_MODEL.md](CONTENT_MODEL.md), [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md).

Rationale:

- Supports **generated worlds**, **replay**, and **cloud-shaped** authority without baking one global static table into every rule path.

Caveat:

- **5.0a** is **docs-only**; no code, schema field tables, or balance numbers.

## 2026-05-09 — Phase 5.0a — capability / material roles; no fixed historical material chain

Decision:

- Model work may use **role abstractions** (e.g. edge material, armor material, smelting capability, metallurgy tier); the engine must **not** assume **iron / bronze / steel** always exist or always form one fixed dependency chain. See [PROGRESSION_MODEL.md](PROGRESSION_MODEL.md).

Rationale:

- Alternate worlds can make different materials **strategically central** or **absent**.

Caveat:

- **Roles** are conceptual in **5.0a**; binding and registry rows ship in later phases.

## 2026-05-09 — Phase 5.0a — generation is candidate-only; validation / compilation is authoritative

Decision:

- **LLM** or other **generators** produce **candidates** only; **deterministic** validation / compilation decides playable **RuleSets**. **AI players** still choose from **legal actions** over **EffectiveRules**. See [AI_DESIGN.md](AI_DESIGN.md), [CONTENT_MODEL.md](CONTENT_MODEL.md).

Rationale:

- Keeps **replay** and **server authority** compatible with generative content without bypassing the rules engine.

Caveat:

- **5.0a** does not add generator or validator implementations.

## 2026-05-09 — Phase 5.0a — RuleSet id + hash + schema_version for replay / cloud

Decision:

- Saved and **async / cloud** sessions must **reference** **RuleSet id**, **content hash**, and **`schema_version`** concepts so **`ActionLog`** replay uses the **same** **EffectiveRules**. See [CLOUD_PLAY.md](CLOUD_PLAY.md).

Rationale:

- Prevents silent mismatch between **log** and **content** across builds and generated worlds.

Caveat:

- **No** wire format or storage schema in **5.0a**.

## 2026-05-09 — Phase 5.0a — visual polish paused after Phase 4 checkpoint

Decision:

- **Visual polish** is **paused** from **5.0a** until the **playable embryo** direction is established; resumption requires **explicit** later phase scoping. See [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md), [PHASE_PLAN.md](PHASE_PLAN.md).

Rationale:

- Avoids **scope bleed** between **terrain / presentation** iteration and **Phase 5** gameplay embryo work.

Caveat:

- **RENDERING.md** and implementation state are unchanged; only **direction / process** gate is updated.

## 2026-05-09 — Phase 5.0a — playtest guide skeleton; Cursor skill for player copy deferred

Decision:

- Add **`docs/player/PLAYTEST_GUIDE.md`** as a **skeleton** (headings + intent notes only). **Defer** a dedicated **Cursor skill** for player guide / civilopedia-style writing until player-facing copy is actually authored.

Rationale:

- Reserves a **player-facing** channel without duplicating steering text; skill is unnecessary until there is recurring author work.

Caveat:

- **PLAYTEST_GUIDE** must stay **player-facing**; implementation detail belongs in **`docs/PHASE_PLAN.md`** and model docs.

## 2026-05-01 — Phase 4.5n — center-anchored MapCamera zoom (wheel; not cursor-anchored)

Decision:

- **`MapCamera`:** **`zoom`**, **`min_zoom` / `max_zoom`**, **`set_zoom_clamped`**; **presentation** **scale** **around** **`vanishing_pres`**; **`perspective_scale_at` * `zoom`** for **billboard** **sizing**. **`to_layout`** **divides** by **`max(zoom, 0.0001)`** **only** **when** **needed** ( **`zoom≈1`** **fast** **paths** **avoid** **FP** **drift** ).
- **`main.gd`:** **wheel** **in** **`_input`**, **`ZOOM_STEP`**, **`center_local`** **correction** **`offset += world_before - world_after`**; **`old_zoom`** **guard** **when** **clamp** **blocks** **factor**; **no** **`Camera2D`**, **no** **mouse-anchored** **zoom** **this** **phase**.

Rationale:

- **Uniform** **zoom** **in** **map** **layer** **space** **keeps** **picking** / **markers** / **forest** **aligned** **through** **`MapCamera`** **only**.

Caveat:

- **`vanishing_pres`** **still** **set** **once** in **`_ready`**; **resize** **does** **not** **recalc**; **mouse**-**anchored** **zoom** **deferred**.

## 2026-05-01 — Phase 4.5m — **MapCamera** plane-space pan (replaces **4.5l** screen-layer pan)

Decision:

- **`MapCamera`** (**`map_camera.gd`**) wraps **`MapPlaneProjection`** + **`camera_world_offset`**; views / **`SelectionController`** use **`camera.to_presentation`** / **`to_layout`** / **`perspective_scale_at`**. **`main.gd`:** **`vanishing_pres`** set **once** in **`_ready`** to **`viewport * 0.5 - MAP_LAYER_ORIGIN`**; map nodes **`position = MAP_LAYER_ORIGIN`** once; right-drag updates **`camera_world_offset`** from **layer-local** **`MapView.to_local`** samples (**grab** invariant: **`offset += prev_world - cur_world`**).

Rationale:

- **4.5l** panned by **moving** **Node2D** **layers** — the **projected** image **slides** as a **flat** **composite**. **4.5m** pans in **layout** **space** **before** **projection** so **recession** / **scale** **update** during drag.

Caveat:

- **4.5n** adds **presentation** **zoom** (**wheel**); still **no** **`Camera2D`**, **bounds**, **inertia**; **window** **resize** does **not** **recompute** **`vanishing_pres`** after **`_ready`**.

## 2026-05-01 — Phase 4.6d — terrain foreground stable; unit occluder additive only

Decision:

- **`TerrainForegroundView`:** **always** **`_draw_plains_forest_front`** on **decorated** **PLAINS**; **`_draw_unit_forest_occluder`** **only** **after**, **if** **`enable_unit_occlusion_test`** **and** **units** **without** **city**.

Rationale:

- **Occupied** hex **replaced** **branch** **dropped** **terrain**-**owned** **clumps**; **layering** **test** must **not** **remove** **hex** **vegetation**.

Caveat:

- **`enable_unit_occlusion_test`** remains **prototype** **overlay**; **final** **read** is **hex**/ **terrain**-**owned** **foreground**.

## 2026-05-01 — Phase 4.6c — unit-aware forest foreground occluder (presentation test)

Decision:

- **`TerrainForegroundView`:** on **decorated** **PLAINS** with **units** and **no** **city**, draw **large** **occluder** from **`anchor_pres`** and **`side`** (**same** formula as **`UnitsView`** **`side`**); **`Scenario`** **read-only**; **controllers** **sync** **`scenario`**, **`map`**, **`queue_redraw`** on **accepted** actions.

Rationale:

- **Hex-only** foreground did **not** **overlap** **units** **meaningfully**; **unit-anchored** **mass** tests **layering** **without** **terrain** **rules**.

Caveat:

- **Prototype** **decoration** **only** — **not** **cover** / **combat** semantics.

## 2026-05-01 — Phase 4.6b-polish — larger woodland clumps, density 0.25

Decision:

- **MapView** **back** forest: **2–3** **clusters** / **decorated** hex, **large** **overlapping** circles + **occasional** **skewed** **quad**; **TerrainForegroundView**: **1–2** **front** **masses** (circles + **triangle**), **stronger** **olive** read, **`forest_front_opacity`** default **0.72**. **`forest_density_ratio`** default **0.25** (**MapView** + **synced** in **`main.gd`**).

Rationale:

- **Live** read was **plot**/ **speckle**; **goal** is **painterly** **woodland** **silhouettes** with **clear** **front**/**back** **layering**.

Caveat:

- Still **PLAINS** **decoration** **only** / **no** **`Terrain.FOREST`**.

## 2026-05-01 — Phase 4.6b-debug — forest visibility + shared projection (TerrainForegroundView)

Decision:

- **`Main`:** **`TerrainForegroundView.camera = _map_camera`** (**same** **`MapCamera`** / **`MapPlaneProjection`** as **`MapView`** / markers) — **not** a **fallback** **`MapPlaneProjection.new()`** in **`_draw()`**.
- **`MapView` / `TerrainForegroundView`:** **raise** procedural forest **alpha** and **stroke/circle** sizes for readability over **terrain** art; **`MapView.forest_back_opacity`** export for quick tuning; **`TerrainForegroundView.forest_debug_log_counts_once`** for **one** **PLAINS**/**decorated** stats line.

Rationale:

- **Live** review: marks were **near-invisible** (**~0.08** alpha, **~2px** dots); **foreground** projection **wiring** was **missing**, so **pan** could **misalign** **layers**.

Caveat:

- Still **decoration-only** / **PLAINS-only** / **no** **`Terrain.FOREST`**.

## 2026-05-01 — Visual-only PLAINS forest decoration prototype (Phase 4.6b; presentation only)

Decision:

- **`MapView`** draws **deterministic** **back** canopy/stroke clumps on a **density**-gated subset of **PLAINS** hexes (after **4.1e** detail); **`TerrainForegroundView`** draws **1–3** **foreground** bush clumps per the **same** hexes; sibling order **MapView** → **CitiesView** → **SelectionView** → **UnitsView** → **`TerrainForegroundView`** → **`SelectionController`**. **`plains_forest_decoration.gd`** holds the **shared** gate (**no** **`Terrain.FOREST`**).

Rationale:

- Exercises **4.6a** **layering** (back vs **foreground** occluder) **without** domain terrain types, **3D**, **shaders**, or **rule** changes.

Caveat:

- **Decoration** **only** — **no** combat/movement/vision semantics; **no** new **PNG**s; future **rasters** → **4.3j**.

## 2026-05-01 — Terrain layering + forest visual model checkpoint (Phase 4.6a; documentation only)

Decision:

- Adopt a **terrain layering** model for future **2.5D** “**forest** / **cover**” **feel**: **terrain** **base** / **back** detail → **cities** → **selection**-**ground** overlays → **units** → **planned** **`TerrainForegroundView`** (**small** foreground occluders) **between** **`UnitsView`** and **`SelectionController`** → **controller** / **HUD**. **4.6a** updates **docs** **only** — **no** **`TerrainForegroundView`** node yet.

Rationale:

- Delivers a **simple** **layered** read (**depth** **without** full **3D**, **custom** **shaders**, or a **gameplay** **terrain** system) while keeping **units**, **cities**, and **selection** **readable**.

Caveat:

- **First** forest-**styled** delivery (**4.6b**) is **visual**-**only** on **PLAINS** — **no** **`Terrain.FOREST`** **enum**, **no** **rules**, **no** **domain** semantics; **procedural** **first**; **rasters** **later** only under **4.3j**.

## 2026-05-01 — Larger prototype map + right-drag pan (Phase 4.5l)

Decision:

- **`HexMap.make_prototype_play_map()`** — **R**=**5**, **91** **cells**; **`make_tiny_test_map()`** **unchanged** **for** **headless** **fixtures**.
- **`Scenario.make_prototype_play_scenario()`** — **same** **three** **units** **as** **tiny**; **`main.gd`** **uses** **this** **for** **editor** **play**.
- **`Main`:** **`_map_layer_pos`** **starts** **at** **`MAP_LAYER_ORIGIN`**; **right-button** **mouse** **drag** **pans** **map** **layers** **`+=`** **`relative`**; **`vanishing_pres`** = **`viewport`** **half-size** **−** **`_map_layer_pos`** **on** **each** **move**; **no** **`Camera2D`**.

Caveat:

- **Rollback** = **single** **`make_tiny_test_scenario()`** **in** **`main`** **and** **remove** **pan** **state**.

## 2026-05-01 — Settler pivot override fine-tune (Phase 4.5k)

Decision:

- **`UnitsView._UNIT_MARKER_PIVOT_BY_TYPE["settler"]`**: **`y`** **`0.88` → `0.86`** (**presentation-only**).

Caveat:

- **Rollback** = restore **`0.88`**.

## 2026-05-01 — Per–**type_id** unit marker pivot overrides (Phase 4.5j)

Decision:

- **`UnitsView._UNIT_MARKER_PIVOT_BY_TYPE`** — **only** **type_id**s whose **marker** **art** **differs** from **`unit_marker_pivot_*`** defaults; **settler** **`Vector2(0.50, 0.86)`** (**4.5k**; **was** **`0.88`** **at** **4.5j** **ship**) (**warrior** unlisted → **default** **`0.90`** **Y**).

Rationale:

- **Settler** **asset** **foot** / **alpha** **margin** **differs** from **warrior**; **per-type** **table** **avoids** **global** **pivot** **drift**.

Caveat:

- **Rollback** = remove **table** / **settler** **entry** and **`_resolved_marker_pivot`**, use **export** **pivots** **only** (**4.5i**).

## 2026-05-01 — Unit marker foot-pivot in texture space (Phase 4.5i)

Decision:

- **`UnitsView`**: **`unit_marker_pivot_x_ratio`** (**default** **`0.50`**) and **`unit_marker_pivot_y_ratio`** (**default** **`0.90`**) — **`anchor_pres`** (**`projection.to_presentation(layout.hex_to_world)`**) aligns to that **fraction** inside the **square** **`draw_texture_rect`**, not the **image** **bottom** **edge** (**prior** behavior = **implicit** **`(0.5, 1.0)`**).
- **Textured** **`Rect2`**: **`anchor_pres - (side * pivot_x, side * pivot_y)`** origin; **`side`** = **`unit_icon_height_ratio`** span × **`perspective_scale_at(world_center)`** — **unchanged**.

Rationale:

- **Asset** **feet** sit **above** the **PNG** **bottom**; anchoring the **rect** **bottom** at the **hex** **center** drew units **too** **high**.

Caveat:

- **Rollback** = restore **`Rect2(..., anchor.y - side, ...)`** with **fixed** **½** / **full-height** **offset** only.

## 2026-05-01 — Projected top-view hex center marker anchoring (Phase 4.5h)

Decision:

- **Units** / **cities:** **anchor** = **`projection.to_presentation(layout.hex_to_world(q, r))`** — **logical** top-view **hex** **center** then **projected**, **not** **centroid(projection(hex corners))** (those differ under **non-affine** **projection**).
- **`MapPlaneProjection.projected_hex_centroid_pres`** **removed** (was **4.5g** only); **`perspective_scale_at(world_center)`**, **polygon** **picking**, **depth** / **`plane_y_scale`** **unchanged**.

Rationale:

- **Live review:** **4.5g** centroid **mis-placed** markers vs **intended** **gameplay** **cell** **center**.

Caveat:

- **Rollback** = restore **4.5g** **centroid** helper + **call** **sites**.

## 2026-05-01 — Civ6-like mild perspective + marker scale/centroid (Phase 4.5g)

Decision:

- **`depth_strength`** **`0.0010` → `0.0004`** — **intended tuning band** **`0.0003`–`0.0005`** for a **mild** strategic-map recession (**Civ6** ballpark), not a **steep** tabletop strip.
- **`plane_y_scale`** **`0.82` → `0.90`** — **less** vertical flattening; **broader** readable board.
- **`MapPlaneProjection.perspective_scale_at(world)`** — **`1.0 / (1.0 + depth_strength * (near_world_y - world.y))`**, same as **`to_presentation`** scale; **UnitsView** / **CitiesView** textured markers multiply **`icon_side`** by this **exactly** (no **lerp**).
- **`MapPlaneProjection.projected_hex_centroid_pres`** — **shoelace** centroid of **projected** hex corners; **units**: **bottom-center** of upright **`draw_texture_rect`** at centroid; **cities**: **centered** textured rect on centroid. **`vanishing_pres`** policy (**viewport center** − **`MAP_LAYER_ORIGIN`**) **unchanged**; **SelectionController** still **picks** on the **full projected hex polygon** (same corners as terrain).
- **`city_marker_center_y_offset_ratio`** default **`0.05` → `0.0`**; **draw** **ignores** pre-projection **Y** nudge (**4.5g** centroid path). **`unit_icon_foot_offset_ratio`** **unused** on textured path (**compat** export).

Rationale:

- **Live review:** **4.5f** still read as **strong** **shear** / **tabletop**; **weaker** **`depth_strength`** + **higher** **`plane_y_scale`** move toward **almost** top-down with **subtle** depth.

Caveat:

- **Rollback** = revert **4.5g** commit; reverts **marker** **scale** + **centroid** anchoring to **4.5f** behavior.

## 2026-05-01 — Perspective tuning + picks + anchors (Phase 4.5f)

Decision:

- **`depth_strength`** **`0.0015` → `0.0010`** — softer **projective** **recession**; **`vanishing_pres`** wiring unchanged.
- **`SelectionController`**: **legal** hexes + **unit** hexes — **`Geometry2D.is_point_in_polygon`** on **projected** corners vs **`to_local(mouse)`** (matches **drawn** **cells**).
- **`unit_icon_foot_offset_ratio`** **`0.20` → `0.24`**; **`city_marker_center_y_offset_ratio`** **`0.05`** (**+layout** **Y** before **project**).

Rationale:

- **4.5e** felt **strong**; **layout**-space **radius** **picks** mis-aligned with **skewed** **hex** **silhouettes**.

Caveat:

- **`marker_hit_radius_ratio`** **unused** for **mouse** **path**; **rollback** = revert **4.5f** **commit**.

## 2026-05-01 — Projective map-plane perspective (Phase 4.5e)

Decision:

- **`MapPlaneProjection`**: replace **affine** **`shear_x_per_world_y`** with **projective** **`w` / `scale`**, **`depth_strength`** **`0.0015`** at ship (**4.5f** softens to **`0.0010`**), **`near_world_y`** **`192.0`**, **`plane_y_scale`** **`0.82`**, **`vanishing_pres`** from **viewport center** − **`MAP_LAYER_ORIGIN`** in **`main.gd`**. **Closed-form** **`to_layout`**.

Rationale:

- **Affine** **4.5d** still read as **shear**; **perspective divide** gives **receding** convergence toward **visible** **center**.

Caveat:

- **Terrain** **UVs** stay **layout**-anchored; slight **non-perspective-correct** **per-hex** **warp** — **prototype** **acceptable**. **Rollback** = **git** revert to **4.5d** **affine**.

## 2026-05-01 — Map-plane shear sign tuning (Phase 4.5d)

Decision:

- **`shear_x_per_world_y`** **`0.12` → `-0.10`** — **`plane_y_scale`** **`0.82`** unchanged; **`MAP_LAYER_ORIGIN`** unchanged. **4.5c** **`MapPlaneProjection`** **API** and **inverse** unchanged.

Rationale:

- **Live:** positive shear read as **lateral** skew vs **receding** plane; **negative** shear reverses **X** drift vs layout **Y** for a better **away-from-viewer** read with the board on the **left**.

Caveat:

- If **`-0.10`** feels strong, try **`-0.08`**; **no** per-layer hacks.

## 2026-05-01 — Shared map-plane projection (Phase 4.5c)

Decision:

- **`MapPlaneProjection`** (**`to_presentation`** / **`to_layout`**) — affine **`shear_x_per_world_y`** **`0.12`**, **`plane_y_scale`** **`0.82`** at ship (**4.5d** adjusts default shear — see **4.5d** entry); **one** instance from **`main.gd`** shared by **`MapView`**, **`SelectionView`**, **`UnitsView`**, **`CitiesView`**, **`SelectionController`**. **`MAP_LAYER_TILT_Y`** / layer **`scale`** **removed**.
- **Terrain / selection:** project **polygon** corners; **UVs** remain **layout**-anchored (**4.1d**). **4.1e** details use **projected** positions.
- **Units / cities:** **layout** anchors + **upright** rects. **Picking:** **`to_layout(to_local(mouse))`** vs **`hex_to_world`**.

Rationale:

- **Receding-plane** read without **3D** / **`Camera2D`**; **foot** anchoring preserved; **icons** not **squashed** by **`Node2D`** scale.

Caveat:

- **Affine** only; **rollback** = restore **`4.5a`** **`Node2D`** **`scale`** + drop projection wiring.

## 2026-05-01 — Map-plane projection design checkpoint (Phase 4.5b; docs only)

Decision:

- **Documentation-only:** Future **faux perspective** should use a **shared** **presentation-space** **map-plane projection** — **forward** (**layout / world** → **draw**) and **inverse** (**picking** / **`SelectionController`**) — **one** canonical path for **terrain**, **selection** geometry, **units**, **cities**, and **hit-tests**.
- **`4.5a`** **unit** **`unit_icon_foot_offset_ratio`** / **foot** anchoring in **`hex_to_world`** space is **approved** and **preserved**; **`MAP_LAYER_TILT_Y`** is **explicitly** **temporary** **flattening**, **not** true **receding-plane** perspective.
- **Units:** **Foot** in **layout** space, then **project**; **prefer** **upright** **billboard** draws **without** inheriting map-plane **squash**. **Cities:** **center** markers **or** **later** placement rule — **no** change **required** now. **Layering:** **terrain back** → **unit** → **optional** foreground **occluder** remains **future**; **no** **forest/cover** in **4.5b**.
- **Checkpoint excludes:** **Camera2D** **zoom/pan**, **real 3D**, **gameplay/domain/content/** **`HexLayout`** changes.

Rationale:

- **Live review:** uniform **Y-scale** does **not** read as **perspective**; steering **now** avoids **divergent** per-view hacks and keeps **readability** / **click alignment** as the **priority**.

Caveat:

- **Implementation** phase must **reconcile** **billboard** icons with **`main.tscn`** **layer** structure and **tests** — **TBD**; **rollback** remains **revert** to **`4.5a`** **Node2D** scale.

## 2026-04-29 — Phase 3.0: Content model envelope decided

Decision:
Phase **3.0** locks a **docs-only** content model: **GDScript** registry modules (added starting **3.1**, under `game/domain/content/`), **stable string IDs** on domain state, **no autoload**, **no JSON / `.tres`** data files yet, **`Scenario`** remains definition-free, and **[CONTENT_MODEL.md](CONTENT_MODEL.md)** is the **authoritative** envelope for Phase **3.1–3.5** implementation.

Rationale:
Keeps Phase **3** content work **deterministic**, **serializable** (state stores IDs; definitions ship with code), and **headless-testable** without hidden globals—aligned with domain-first architecture and future cloud/save constraints.

Caveat:
**Exact definition field shapes** are finalized **per subphase** (3.1–3.5), not all in **3.0**; this checkpoint fixes conventions and boundaries, not every stat column.

## 2026-04-29 — Phase 2.6: core loop frozen; CORE_LOOP.md + smoke test

Decision:
Phase **2.x** core loop is **frozen** as the baseline immediately before Phase **3** content foundation. **[CORE_LOOP.md](CORE_LOOP.md)** is the human-readable summary of what the prototype does today (playable loop, log order, placeholders, F5 checklist, validation command). **`game/ai/tests/test_core_loop_ai_smoke.gd`** is the headless **end-to-end** guard: AI drives **`GameState.try_apply`** until **`unit_produced`** appears and turn number reaches **2+**, without choosing engine log types.

Rationale:
Entering Phase **3** with only scattered docs and partial tests risks drift between “what we think works” and the **actual** loop. One short checkpoint doc plus one smoke test keeps **documentation and behavior aligned** at low cost.

Caveat:
**2.6** is **not** UI/HUD polish, not final balance, and not a replacement for Phase **4** presentation quality.

## 2026-04-28 — Phase 2.5: city actions in LegalActions + rule-based AI

Decision:
**`FoundCity`** and **`SetCityProduction`** are enumerated in **`LegalActions.for_current_player`** (legality-only; deterministic order after **`MoveUnit`** entries), and **`RuleBasedAIPlayer.decide`** selects them before the existing one-**`move_unit`**-per-segment / **`end_turn`** policy when the scenario calls for it.

Rationale:
The rule-based AI can drive the core **found → set production → move → end** loop using existing action schemas and **`GameState.try_apply`** only, without new types or engine-event “actions.”

Caveat:
Policy stays deterministic and shallow (no scoring, planning, or LLM). **`LegalActions`** lists every validator-legal city action; it does not encode “only one city” or other strategic cuts.

## 2026-04-27 — Initial Engine Direction

Decision:
Use Godot as the initial prototyping engine.

Rationale:
- permissive MIT license
- good fit for 2D/strategy prototyping
- low licensing risk
- fast iteration
- no revenue share/runtime fee

Caveat:
The architecture must not make core rules inseparable from Godot scenes.

## 2026-04-27 — AI Direction

Decision:
Start with deterministic rule-based AI.

Rationale:
- debuggable
- testable
- works offline
- creates legal-action interface needed for future LLM AI

Caveat:
LLM adapters may be explored later, but must choose from generated legal actions.

## 2026-04-27 — Cloud Direction

Decision:
Design for asynchronous play-by-cloud, but do not build official hosting first.

Rationale:
- async turns fit 4X gameplay
- avoids early operational burden
- enables Bring Your Own Server / Private Cloud

Caveat:
Server-authoritative architecture must be preserved for future cloud mode.

## 2026-04-27 — Scripting language for Godot (Phase 1.x)

Decision:
Phase 1.x uses Godot 4.x with GDScript as the default scripting language; C# is deferred to avoid introducing a .NET dependency during early prototyping.

Rationale:
- GDScript ships with Godot; no separate .NET SDK or Mono build required on the machine or in the repo for contributors to open and run the project.

Caveat:
C# may be reconsidered later only with an explicit steering decision to accept the .NET dependency.

## 2026-04-27 — Axial hex coordinates (Phase 1.1)

Decision:
Phase 1.1 uses axial (q, r) hex coordinates in the domain layer; cube conversion is deferred; distance-style helpers are deferred until a later phase needs them.

Rationale:
- Minimal representation, simple neighbor lookup, orientation-neutral at the domain layer, and compatible with later cube math for distance, line, and range.

Caveat:
Later phases may add `to_cube()`, `distance()`, or range helpers when movement or other rules need them; the steering documents should be updated when that happens.

## 2026-04-27 — Domain map model (Phase 1.2)

Decision:
Phase 1.2 introduces **`HexMap`**: a finite set of cells stored as `Dictionary[Vector2i -> int]`, with **public queries taking `HexCoord`**. `Terrain` is a minimal inline enum (`PLAINS`, `WATER`) with no gameplay effects in 1.2. A single canonical 7-hex test map is provided by the static `HexMap.make_tiny_test_map()`.

Rationale:
- `Vector2i` keys are value-based and work correctly with `has()`; `HexCoord` remains the domain identity at the API.
- Two terrain values are enough to exercise `terrain_at` without pre-committing to a full 4X terrain taxonomy.
- One factory method keeps the fixture consistent for later rendering and rules phases.

Caveat:
Later phases will likely introduce a `Cell` or richer `Terrain` model (costs, ownership, etc.); that will require an explicit steering update before implementation.

## 2026-04-27 — HexMap.read_coords (Phase 1.2 follow-up for Phase 1.3)

Decision:
`HexMap` adds **`coords()`** — a read-only list of all occupied cells as `HexCoord` instances, without exposing the internal `Vector2i` dictionary keys. **Iteration order is unspecified** in Phase 1.2.

Rationale:
Presentation (e.g. rendering) must **derive** what to draw from domain state, not hand-duplicate a coordinate list. `coords()` gives a single source of truth for “which cells exist” without mutating the map or returning raw storage types.

Caveat:
If a future system needs a stable order (e.g. deterministic serialisation), the steering documents and API must be updated to specify it.

## 2026-04-27 — Map rendering (Phase 1.3)

Decision:
**Phase 1.3** draws the **tiny test** `HexMap` using a single **`MapView` (`Node2D`)** and **`_draw()`**. A pure static helper **`MapView.compute_draw_items(map, layout)`** turns domain state into polygon colors and corner lists. `compute_draw_items` iterates **`map.coords()`** and **`terrain_at(coord)`**; it does **not** use a hand-duplicated coordinate list. **[HexLayout](../game/presentation/hex_layout.gd)** encodes pointy-top axial-to-world layout with `SIZE` 32. Placeholder terrain colors and scope are documented in [RENDERING.md](RENDERING.md).

Rationale:
One `Node2D` plus `_draw()` is minimal; derived drawing from `coords()` matches the “rendering reflects domain” rule. Pointy-top layout is a common default; the domain remains orientation-neutral in [HEX_COORDINATES.md](docs/HEX_COORDINATES.md).

Caveat:
**Orientation, tile size, palette, camera, input, and TileMap** are **not** locked for production; a future phase or steering pass may revise them.

## 2026-04-27 — Unit domain and Scenario (Phase 1.4)

Decision:
**Phase 1.4** introduces an immutable **`Unit`** and **`Scenario`** in `game/domain/`: a `Unit` is `(id, owner_id, position)` as `RefCounted` data; a **`Scenario`** holds a `HexMap` and a fixed list of units, validated at construction (positions on the map, unique unit ids), with read-only query APIs and **`make_tiny_test_scenario()`** as the canonical three-unit, two-owner fixture on PLAINS only, with `(-1,0)` WATER unoccupied.

Rationale:
**Smallest viable** representation: integers for **unit and owner ids** without a `Player` class; a single **`Scenario`** bundle unblocks **Phase 1.5** and later rules without entangling `Node` or global state.

Caveat:
**Rendering, selection, movement, actions, a `Player` type, owner palette, and stacking / ZoC rules** remain **deferred**; this phase does not define gameplay loops or presentation.

## 2026-04-28 — Unit markers in presentation (Phase 1.4b)

Decision:
**Phase 1.4b** introduces **`UnitsView`**, a separate **`Node2D`** **sibling** of **`MapView`**, both parented by **`Main`** in [main.tscn](../game/main.tscn) with [main.gd](../game/main.gd) as the only wiring: **`Main` owns a single `Scenario` instance and a single `HexLayout`**, passing **`scenario.map`** and **`layout`** to **`MapView`**, and **`scenario`** and **`layout`** to **`UnitsView`**. **`UnitsView` derives** marker positions, count, and placeholder **owner** colors from **`Scenario.units()`** only (via static **`compute_marker_items`**); markers are **simple drawn circles** with a thin outline.

Rationale:
Keeps **terrain** and **units** as two presentation concerns; one **`Scenario` + one `HexLayout`** prevent map/units/geometry from drifting. Derived drawing matches the “rendering reflects state, not owns it” rule from [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md).

Caveat:
**Selection, movement, input, animation, sprites, the warrior asset, text labels, health bars, a final owner palette, and gameplay rules** remain **deferred**; 1.4b is read-only display only.

## 2026-04-28 — Selection and legal destinations (Phase 1.5)

Decision:
**Phase 1.5** adds **`MovementRules.legal_destinations(scenario, unit_id)`** in [game/domain/movement_rules.gd](../game/domain/movement_rules.gd) (neighbor-only, on-map, **not WATER**, **not occupied**). Presentation adds **`SelectionState`** ( **`RefCounted`**, `unit_id` only), **`SelectionController`** (**`_unhandled_input`**, hit-test markers, **no `UnitsView` reference**), and **`SelectionView`** ( **`compute_overlay_items`** + **`_draw`** ring via **`PackedVector2Array`** closed polyline, destination fills). **`Main`** wires one **`Scenario`**, **`HexLayout`**, and **`SelectionState`** to views. **`HexMap` / `Terrain`** stay tag-only; WATER-as-impassable is documented in [MOVEMENT_RULES.md](MOVEMENT_RULES.md).

Rationale:
Keeps **rules** in a small static domain API; keeps **selection** as **non-authoritative** client state; overlays **derive** from domain + selection so highlights are never truth.

Caveat:
**Actual movement**, **`MoveUnit`**, **validators**, **action log**, **turn ownership**, **AI**, **save/load**, and **final UX** for selection remain **deferred**.

## 2026-04-28 — MoveUnit, GameState, ActionLog (Phase 1.6)

Decision:
**Phase 1.6** adds **`MoveUnit`** ([game/domain/actions/move_unit.gd](../game/domain/actions/move_unit.gd)) as a versioned **`Dictionary`** schema, **`GameState.try_apply`** ([game_state.gd](../game/domain/game_state.gd)) as the sole local mutation entry point, and **`ActionLog`** ([action_log.gd](../game/domain/action_log.gd)) with **deep-duplicated** stored and returned entries. **`MoveUnit.apply`** returns a **new `Scenario`** with a **replaced `Unit`**, preserving the **`HexMap`** reference. **`MovementRules.legal_destinations`** remains the legality oracle inside **`MoveUnit.validate`**. **[SelectionController](../game/presentation/selection_controller.gd)** submits moves only via **`try_apply`**; **destination** hit-test precedes **unit-marker** hit-test; on accept it re-points **`units_view`** / **`selection_view`** and **clears** selection.

Rationale:
Matches [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md) action pipeline; keeps **`Unit`/`Scenario`** immutable per instance; **`try_apply`** is the future cloud-shaped boundary.

Caveat:
**Turn order**, **AI**, **persistence**, **structured rejection log**, **replay UI**, and **movement animation** remain **deferred**.

## 2026-04-28 — TurnState, EndTurn, current-player gate (Phase 1.7)

Decision:
**Phase 1.7** adds immutable **`TurnState`** ([turn_state.gd](../game/domain/turn_state.gd)) with **`advance()`**, **`EndTurn`** ([end_turn.gd](../game/domain/actions/end_turn.gd)) as a versioned **Dictionary**, and **`GameState.turn_state`** updated only through **`try_apply`**. A **common gate** in **`GameState.try_apply`** enforces **`actor_id`** presence/type and **`actor_id == current_player_id()`** for both **`move_unit`** and **`end_turn`**. **`EndTurn.validate`** is **structural only**; **`not_current_player`** is **not** a **`EndTurn.validate`** reason. Accepted **`end_turn`** log entries include **`turn_number_before`** and **`next_player_id`**. Presentation adds **`TurnLabel`** and **`EndTurnController`** ( **Space** ); **`SelectionController`** refreshes the label after accepted moves. Selection may still target any unit; illegal-owner moves are rejected at **`try_apply`**.

Rationale:
Keeps turn truth in the domain next to **`Scenario`**; one gate avoids duplicating “whose turn” checks in every action validator; **`EndTurn`** stays easy to serialize like **`MoveUnit`**.

Caveat:
**Phased turns** (movement vs production), **AI end-turn**, **restricting selection to current player**, and **online turn order** remain **deferred**.

## 2026-04-28 — Legal actions + rule-based AI (Phase 1.8)

Decision:
**Phase 1.8** adds **`LegalActions.for_current_player`** ([legal_actions.gd](../game/domain/legal_actions.gd)) — deterministic **`MoveUnit`** enumeration from **`MovementRules`** plus trailing **`EndTurn`** — **`RuleBasedAIPlayer.decide`** ([rule_based_ai_player.gd](../game/ai/rule_based_ai_player.gd)) under **`game/ai/`**, and **`AITurnController`** ([ai_turn_controller.gd](../game/presentation/ai_turn_controller.gd)) on **`KEY_A`**. AI submission is only via **`GameState.try_apply`**; **`decide`** returns **`{}`** defensively on empty or unrecognized **`legal_actions`**. One key press applies at most one action; no **`_process`** automation. Topic doc: [AI_LAYER.md](AI_LAYER.md).

Rationale:
Matches [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md): legal generation stays domain-shaped; AI choice stays in an **`ai/`** module; Godot input stays in presentation. **`try_apply`** remains the single mutation gate for cloud-shaped futures.

Caveat:
**Multi-action plans**, **LLM adapters**, **planner AI**, **auto-run to end of turn**, and **AI identity per seat** remain **deferred**.

## 2026-04-28 — ActionLog-derived one-move-per-turn AI policy (Phase 1.8b)

Decision:
**Phase 1.8b** adds **`RuleBasedAIPolicy.has_actor_moved_this_turn(action_log, actor_id)`** ([rule_based_ai_policy.gd](../game/ai/rule_based_ai_policy.gd)): **newest-first** scan of **`ActionLog`**; first **`end_turn`** ⇒ “not moved this segment”; first matching **`move_unit`** ⇒ “moved”. **`RuleBasedAIPlayer.decide`** consults this helper and returns **`EndTurn`** when the current player already moved, else keeps the Phase 1.8 move preference. **`LegalActions`**, **`GameState`**, schemas, and **`AITurnController`** are unchanged.

Rationale:
Avoids infinite **`MoveUnit`** chains on the tiny map without movement points, without **`LegalActions` lying about legality**, without schema bumps, and without hidden mutable AI state — **pure derive-from-log** stays replay-shaped.

Caveat:
**Flexible budgets** (N moves per turn), **phase sub-steps**, and **AI that differs from human caps** remain **deferred** until explicitly steered.

## 2026-04-28 — ActionLog debug surfacing (Phase 1.9)

Decision:
**Phase 1.9** adds **`LogView`** ([log_view.gd](../game/presentation/log_view.gd)) — **`extends Label`**, **`MAX_ENTRIES` = 10**, **`compute_text`** / **`format_entry`** static helpers, **tail-only** display (**newest at bottom**). It reads **`game_state.log`** only via **`size()`** and **`get_entry(i)`**; **no** **`ActionLog`** API changes and **no** mutation of **`GameState`** or entries. **`main.gd`** wires **`LogView`** and passes it to **`SelectionController`**, **`EndTurnController`**, and **`AITurnController`**, each calling **`if log_view != null: log_view.refresh()`** after **accepted** **`MoveUnit`**, **`EndTurn`**, or AI steps — **explicit refresh**, **no** polling, **no** replay/undo.

Rationale:
Makes the **append-only** log visible in the prototype while keeping the action pipeline and log semantics identical; optional **`log_view`** on controllers avoids tight coupling for headless or alternate scenes.

Caveat:
**Structured export**, **filter/search**, **rich replay UI**, and **rejected-action logging** remain **deferred**.

## 2026-04-28 — Long-term phase roadmap clarified (Phases 1–7)

Decision:
The forward roadmap in [PHASE_PLAN.md](PHASE_PLAN.md) is restructured into **Phases 2–7** (**core 4X loop**, **game content foundation** with **3.0–3.5**, **visual identity / presentation** with **4.0–4.5**, **strategic dynamics**, **Empire of Minds worldbuilding and identity**, **balance / content iteration**). Prior **cloud** milestones (**Async Cloud**, **Private Cloud / Self-Host**, **Server Manager**) are preserved verbatim in a **Deferred — Cloud / Self-Host roadmap** appendix and **[CLOUD_PLAY.md](CLOUD_PLAY.md)** remains canonical cloud steering — decoupled from gameplay numbering so **Phases 2–7** can be refined without renumbering infrastructure.

Rationale:
Separates **core systems**, **content model**, **visual presentation**, **world identity**, and **balance iteration** to limit **scope bleed** and keep each phase narrow enough to validate per [IMPLEMENTATION_GUIDE.md](IMPLEMENTATION_GUIDE.md).

Caveat:
**Phases 2–7** are **roadmap-level**; **Must not** and **Validation** will be refined as **Phase 2** progresses. **Placeholder** rendering may continue in **Phase 2.x / 3.x**; **full visual identity** belongs to **Phase 4**.

## 2026-04-28 — City domain + CitiesView (Phase 2.1)

Decision:
**Phase 2.1** adds **`City`** ([city.gd](../game/domain/city.gd)), extends **`Scenario`** ([scenario.gd](../game/domain/scenario.gd)) with **`cities()`**, **`city_by_id`**, **`cities_at`**, **`cities_owned_by`**, and **replay-safe** **`peek_next_unit_id()` / `peek_next_city_id()`** with **`Scenario.new(map, units)`** backward compatibility and **auto** counters from listed entities when not explicit. **`CitiesView`** ([cities_view.gd](../game/presentation/cities_view.gd)) provides **`compute_marker_items`** placeholder diamonds; [main.tscn](../game/main.tscn) draw order is **MapView → CitiesView → SelectionView → UnitsView**. **No** new actions, **no** **`GameState.try_apply`** changes; **`make_tiny_test_scenario()`** stays city-free.

Rationale:
Establishes cities in the **immutable domain bundle** before **FoundCity**; counters default safely for **two-arg** **`Scenario.new`** while allowing explicit pass-forward for future consumption/removal. Presentation stays **derived-only**.

Caveat:
**`main.gd`** does not re-point **`CitiesView`** after moves; acceptable while the canonical loop has **zero** cities.

## 2026-04-28 — Scenario pass-forward hardening (Phase 2.2a)

Decision:
**`MoveUnit.apply`** now returns **`Scenario.new(map, new_units, cities, peek_next_unit_id, peek_next_city_id)`** read from the input **`Scenario`**, so **cities** and **replay-safe counters** are not dropped on move.

Rationale:
Prevents silent loss of city state and **id** monotonicity before **`FoundCity`** and production; **`apply`** still replaces only the moved **`Unit`** and allocates **no** new ids inside **`apply`**.

Caveat:
Every **future** domain path that constructs a **`Scenario`** from a prior snapshot must **explicitly** pass **`cities`** and **`peek_*`** values (or deliberately document a reset); see [CITIES.md](CITIES.md).

## 2026-04-28 — FoundCity action (Phase 2.2b)

Decision:
**Phase 2.2b** introduces **`FoundCity`** ([found_city.gd](../game/domain/actions/found_city.gd)) as a **versioned** **`Dictionary`** action dispatched only through **`GameState.try_apply`**: structural **`validate`**, **`apply`** returns a **new** **`Scenario`** with the **founding unit removed**, a **new** **`City`** at that **hex** using **`city_id = peek_next_city_id()`**, **`peek_next_city_id()`** advanced by **1**, and **`map` / other units / existing cities / `peek_next_unit_id()`** preserved. **`created_city_id`** is read **before** **`apply`** for **deterministic** **`ActionLog`** entries. **`SelectionController`** uses **`KEY_F`** when a **unit** is **selected**; **`LogView`** formats **`found_city`** lines.

Rationale:
Establishes the **first city-creation** path through the same **validate → apply → log → refresh** pipeline as **`move_unit`** / **`end_turn`**, with **monotonic** **city ids** and **no** hidden **`Scenario`** mutation.

Caveat:
**Any-unit founding** is **temporary**; **`LegalActions`** and **AI** **do not** emit **`found_city`** yet (**Phase 2.6**). **Production**, **economy**, and **settler** eligibility belong in **later** phases (**Phase 3.1** unit definitions).

## 2026-04-28 — SetCityProduction + `City.current_project` (Phase 2.3)

Decision:
**Phase 2.3** adds **`current_project`** on **`City`** (**`null`** or **`Dictionary`**, stored via **`duplicate(true)`** in **`City._init`** when a **`Dictionary`** is supplied) and **`SetCityProduction`** ([set_city_production.gd](../game/domain/actions/set_city_production.gd)) routed through **`GameState.try_apply`**. **`apply`** replaces only the target **`City`** in a **new** **`Scenario`**; **`map`**, **units**, **non-target** cities, and **`peek_next_*`** are **preserved**. **`project_type`** **`"produce_unit"`** installs **`progress: 0`**, **`cost: 2`**; **`"none"`** clears. **`LogView`** formats **`set_city_production`**. **`SelectionController`** **`KEY_P`** submits **`produce_unit`** for the **lowest-id** eligible **current-player** **city** (debug only).

Rationale:
Establishes **city build state** in the **immutable** domain bundle with the same **validate → apply → log** pipeline; defers **tick** / **`ProduceUnit`** so Phase 2.3 remains **state-only**.

Caveat:
**`LegalActions` / AI** do **not** enumerate **`set_city_production`**. **Production progress on** **`end_turn`** is **Phase 2.4a**; **completion** / **`ProduceUnit`** is **Phase 2.4b**.

## 2026-04-28 — Production progress tick on EndTurn (Phase 2.4a)

Decision:
**Phase 2.4a** adds **`ProductionTick.apply_for_player`** ([production_tick.gd](../game/domain/production_tick.gd)), invoked **only** from **`GameState.try_apply`** on **accepted** **`end_turn`**, **after** **`EndTurn.validate`** and **before** **`TurnState.advance`**. **Ending-player** cities with **`current_project != null`** gain **`progress` += 1**; events logged as **`production_progress`** ( **`source`: `"engine"`** ) in **ascending `city.id` order**, **then** the **`end_turn`** entry. **`progress`** may **exceed** **`cost`**; **no** unit spawn, **no** project clear, **no** counter allocation. **`LogView`** formats **`production`** lines.

Rationale:
Keeps **player** **`action_type`** surface unchanged while making **production** **observable** and **replay-ordered**; defers **completion** / **`ProduceUnit`** to **2.4b**.

Caveat:
**`production_progress`** must **not** become a **`try_apply`** action or **`LegalActions`** entry.

## 2026-04-28 — Production completion on EndTurn (Phase 2.4b)

Decision:
**Phase 2.4b** extends **`ProductionTick.apply_for_player`** ([production_tick.gd](../game/domain/production_tick.gd)) so that when **`progress_after` >= `cost`** and **`project_type`** is **`produce_unit`**, the engine emits **`unit_produced`** immediately after that city’s **`production_progress`**, appends **one** **`Unit`** at **`city.position`**, sets **`current_project`** to **`null`**, increments **`peek_next_unit_id()`** by the number of completions, and leaves **`peek_next_city_id()`** unchanged. **No** overflow carry. **`unit_produced`** is **not** a player action; **`LogView`** formats **`unit_produced`** lines.

Rationale:
Completes the minimal **produce_unit** loop while keeping **`try_apply`** and **`LegalActions`** surfaces unchanged.

Caveat:
**No** production queues or **`ProduceUnit`** **player** action; stacking remains **unlimited** on a hex for this phase.

## 2026-04-28 — Pending production delivery (Phase 2.4c)

Decision:
**Phase 2.4c** splits **completion** from **delivery**: **`ProductionTick`** only increments **`progress`** and sets **`ready: true`** when **`produce_unit`** reaches **`cost`**; **`ProductionDelivery.deliver_pending_for_player`** ([production_delivery.gd](../game/domain/production_delivery.gd)) runs in **`GameState.try_apply`** **after** **`turn_state` advances** and **after** the **`end_turn`** log entry, spawning **Units** and appending **`unit_produced`** for the **incoming** **`current_player_id`**. **`GameState._init`** runs the same delivery for the **opening** current player when the **`Scenario`** already contains **`ready`** projects. There is **no** separate **StartTurn** action.

Rationale:
Prevents the **opponent** from interacting with **newly completed** production **before** the **owner**’s **next** turn.

Caveat:
**Replay** / tools that assumed **`unit_produced`** immediately after **`production_progress`** must update to **post-`end_turn`** ordering.

## 2026-04-29 — Unit definitions and founding gate (Phase 3.1)

Decision:

- **`UnitDefinitions`** registry **`settler`** / **`warrior`**; lookup via **`get_definition(id)`** (**`get`** is not a valid **GDScript** method name on **`RefCounted`** — see **`unit_definitions.gd`** comment and [DECISION_LOG.md](DECISION_LOG.md)).
- **`Unit.type_id`** added (**default** **`"warrior"`** for backward compatibility).
- **`FoundCity`** requires **`UnitDefinitions.can_found_city(type_id)`**; **`unit_type_cannot_found`** when the type cannot found (unknown **`type_id`** included).
- **`ProductionDelivery`** spawns produced units with **`type_id`** **`"warrior"`** until **Phase 3.3** city **project** definitions; **`unit_produced`** event shape unchanged.

Rationale:

- Smallest **useful** content step aligned with [CONTENT_MODEL.md](CONTENT_MODEL.md).
- **Canonical scenario** seeds **one settler per player** so the **Phase 2** loop shape and **`RuleBasedAIPlayer`** need **no** code change.
- **Project → unit type** mapping stays deferred to **3.3**.

Caveat:

- **No** combat stats, **no** movement rules by type, **no** visual differentiation by **`type_id`** yet.
- **GDScript / Godot 4:** registry **lookup** is **`UnitDefinitions.get_definition(id)`**, not **`get`**, because **`static func get`** on **`RefCounted`** is rejected (signature clash with **`Object.get`**).

## 2026-04-29 — Terrain rule definitions (Phase 3.2)

Decision:

- **`TerrainRuleDefinitions`** registry **[`plains` / `water`](../game/domain/content/terrain_rule_definitions.gd)** with **`passable`**, **`movement_cost`** ( **`999`** for **water** — data only; range still one hex), **`get_definition`**, **`terrain_id_for_hex_map_value`**, **`is_passable_hex_map_value`**.
- **`MovementRules.legal_destinations`** consults **`TerrainRuleDefinitions`** for passability; **`HexMap.Terrain`** enum remains map storage.
- Unknown **`HexMap.Terrain`** values map to **`TERRAIN_ID_UNKNOWN`** (empty string) and are **impassable**.
- **`FoundCity.validate`** still checks **`HexMap.Terrain.WATER`** for **`tile_is_water`**; consolidating with the registry is **deferred**.

Rationale:

- Adds the **[CONTENT_MODEL.md](CONTENT_MODEL.md)** terrain seam **without** storage migration, pathfinding, or loop-shape changes.

Caveat:

- **`movement_cost`** does not affect **`legal_destinations`** yet.
- **`get_definition`** naming follows the Phase **3.1** / **`Object.get`** caveat.
- Two terrain checks (**movement** vs **founding**) until a later consolidation phase.

## 2026-04-29 — City project definitions (Phase 3.3)

Decision:

- **`CityProjectDefinitions`** registry with first project **`produce_unit:warrior`** ( **`game/domain/content/city_project_definitions.gd`** ).
- **`SetCityProduction`** **`schema_version`** **`2`**: action carries **`project_id`** only (**no** **`project_type`** field, **no** **`schema_version` `1`** compatibility in validation).
- **`City.current_project`** carries **`project_id`** when set via **`apply`**; **`cost`** comes from the registry; **`project_type`** **`produce_unit`** remains on **`current_project`** for engine logic.
- **`ProductionTick`** may append optional **`project_id`** on **`production_progress`** when the source project had it; **`LogView`** may ignore it.
- **`ProductionDelivery`** uses **`CityProjectDefinitions.produces_unit_type(project_id)`** for spawned **`Unit.type_id`**, with **`"warrior"`** fallback for missing / unknown **`project_id`** (legacy fixtures only).

Rationale:

- Removes “hardcoded warrior production” as an action **shape** concern without opening **`produce_unit:settler`** or city-spam pressure in the same slice.

Caveat:

- **`produce_unit:settler`** and additional project rows are **deferred**.
- **`unit_produced`** still carries **no** **`unit_type_id`** / **`project_id`** (additive event churn deferred).
- Legacy **`current_project`** without **`project_id`** is supported only as transitional safety for in-flight **`Dictionary`** state in **tests and hand-built fixtures** (there is **no** save/load path yet).

## 2026-04-29 — Progression model checkpoint (Phase 3.4a)

Decision:

- Add **[PROGRESSION_MODEL.md](PROGRESSION_MODEL.md)** as the **systematic model** for future **sciences**, **breakthroughs**, **unlock targets**, **modifiers/effects/conditions**, and **detection** vocabulary — **documentation-only**.
- **Phase 3.4a** does **not** change **CONTENT_MODEL.md** (general contract) or canonicalize workbook / **CONTENT_BACKLOG** lists; those remain **design raw material**.
- **Deterministic-first** rule for any **replay-critical** progression; **LLM** roles limited to **non-authoritative** advisory / tooling unless explicitly steered otherwise later.

Rationale:

- Aligns constrained implementers and design notes **before** **3.4b+** code (registries, gating, detectors).

Caveat:

- **`ScienceDefinitions`**, breakthrough **registries**, and **LegalActions** / **`GameState`** unlock wiring remain **future** subphases; **no** gameplay or schema change in **3.4a**.

## 2026-04-29 — ProgressDefinitions seed (Phase 3.4b)

Decision:

- Add **`ProgressDefinitions`** in **[progress_definitions.gd](../game/domain/content/progress_definitions.gd)** — **five** ancient/foundations seed rows (**`foraging_systems`**, **`stone_tools`**, **`controlled_fire`**, **`oral_surveying`**, **`animal_tracking`**), all **`category`** **`science`**, **`era_bucket`** **`ancient_foundations`**.
- **Metadata-only**: **`concrete_unlocks`**, **`systemic_effects`**, **`future_dependencies`** as typed target rows; **no** enforcement, **no** preloads of other registries, **no** **`target_id`** validation against existing content.

Rationale:

- Validates **[PROGRESSION_MODEL.md](PROGRESSION_MODEL.md)** shape **before** unlock enforcement.
- One **forward-compatible** registry name (`ProgressDefinitions`) rather than several narrow registries too early.

Caveat:

- **`target_id`** values may reference **future** registries and systems — **not** enforced in **3.4b**.
- **No** gating, **no** breakthrough detectors, **no** **`LegalActions`** / **`GameState`** consumption yet.

## 2026-04-29 — Unlock state and deterministic gating (Phase 3.4c)

Decision:

- **`ProgressState`** lives on **`GameState`**, **not** **`Scenario`** — **player-specific** unlock targets (**`target_type`** + **`target_id`**) as immutable **`RefCounted`** snapshots.
- **Default seed:** every **initial** **`TurnState.players`** id gets **`city_project` / `produce_unit:warrior`** unlocked when **`GameState`** is constructed without an explicit **`ProgressState`**.
- **`SetCityProduction`**: **`GameState.try_apply`** enforces unlock **after** **`SetCityProduction.validate`** succeeds — rejection reason **`project_not_unlocked`** (**not** a **`validate`** reason). **`PROJECT_ID_NONE`** is **never** gated.
- **`LegalActions`** mirrors the gate for enumerated **`SetCityProduction`** (**`PROJECT_ID_PRODUCE_UNIT_WARRIOR`**); **`progress_state == null`** remains **ungated** for **synthetic** test shells.

Rationale:

- **Deterministic** core enforcement **without** changing action **schemas** or **`SetCityProduction`** **`validate`/`apply`** signatures.
- Keeps **`Scenario`** focused on **world / entity** state; unlock metadata stays **session-local**.

Caveat:

- **No** progress **accumulation** in **`GameState`**; **`LegalActions`** does **not** read **`ProgressDefinitions`**; **`SetCityProduction.validate`** does **not**; **`complete_progress`** (**Phase 3.4e**) is the **first** **`try_apply`** path that applies **`ProgressDefinitions`** via **`ProgressUnlockResolver`**; **no** breakthrough **detectors**; **no** **save/load** of **`ProgressState`** yet.

## 2026-04-29 — Apply progress-definition unlocks (Phase 3.4d)

Decision:

- Add **`ProgressUnlockResolver`** ([progress_unlock_resolver.gd](../game/domain/progress_unlock_resolver.gd)) — **`complete_progress`**, **`Dictionary`** result (**`ok`**, **`reason`**, **`progress_state`**, **`unlocked_targets`**); preloads **`ProgressDefinitions`** only here.
- Extend **`ProgressState`** with **`completed_progress_ids`** per owner (sorted, deduped); **no** content-registry preload on **`ProgressState`**.
- Resolver applies only **`concrete_unlocks`** and **`systemic_effects`**; **`future_dependencies`** stay **metadata-only** (not copied into **`unlocked_targets`**).
- **No** **`GameState`**, action, or **`LegalActions`** integration in this subphase.

Rationale:

- Keeps **`ProgressState`** generic; centralizes the **`ProgressDefinitions`** dependency in one helper.
- Deterministic, testable bridge with **no** gameplay loop change.

Caveat:

- **No** detectors; **no** progress **accumulation** tied to play; **no** **`future_dependencies`** semantics yet; **no** UI / save / replay wiring for **`completed_progress_ids`**.

## 2026-04-29 — Manual CompleteProgress action (Phase 3.4e)

Decision:

- Add player-submitted **`complete_progress`** ([complete_progress.gd](../game/domain/actions/complete_progress.gd)), **`schema_version: 1`**, wired in **`GameState.try_apply`** after the **common** current-player gate.
- **`CompleteProgress.validate`**: **`progress_state_null`** → **`wrong_action_type`** → **`unsupported_schema_version`** → **`malformed_action`** (**`actor_id`**, non-empty **`progress_id`**) → **`unknown_progress_id`** → **`progress_already_completed`** — **no** **`current_player`** check (owned by **`GameState`**).
- On accept: **`ProgressUnlockResolver.complete_progress`**, replace **`progress_state`**, append **`ActionLog`** entry with **`unlocked_targets`** delta; **`ActionLog`** deep-copies.
- **`complete_progress`** is **not** enumerated by **`LegalActions`** and **not** used by **AI**; **no** input-controller binding in this subphase.
- **`LogView`** formats **`complete_progress`** as **`[+N unlocks]`**.

Rationale:

- **Deterministic**, **replayable** bridge from “progress completed” to **`ProgressState`** unlocks.
- Supports future **debug/UI/detectors** without implementing detectors now.

Caveat:

- **No** detectors; **no** progress **accumulation**; **no** **UI** / **AI** use; the **five** seed **`ProgressDefinitions`** rows do **not** unlock **`city_project`** targets, so **`SetCityProduction`** legality is **unchanged** for normal play; **`future_dependencies`** remain **metadata-only**.

## 2026-04-30 — Manual progress debug input (Phase 3.4f)

Decision:

- **`KEY_G`** in **`SelectionController`** submits **`CompleteProgress`** with **hardcoded** **`progress_id`** **`foraging_systems`** for the **current player**; **`turn_label`** / **`log_view`** refresh on **accept**; **no** **`scenario`** re-point or view redraws.

Rationale:

- Simplest **F5 / manual** path to exercise the **progression** chain end-to-end without touching **`LegalActions`** or **AI**.

Caveat:

- **One-shot** per player for that **`progress_id`** (**`progress_already_completed`** on repeat) until cycling / UI / detectors exist.

## 2026-04-30 — First deterministic progress detector (Phase 3.4g)

Decision:

- Introduce **`ProgressDetector`** ([progress_detector.gd](../game/domain/progress_detector.gd)) — **candidate-only**: **`suggested_complete_progress_actions(game_state)`** returns **`CompleteProgress`** action **`Dictionary`** values; **first rule** is accepted **`found_city`** ⇒ **`controlled_fire`** when not already completed. **No** **`try_apply`**, **no** mutation of **`progress_state`** or **`log`**, **no** **`LegalActions`** / **AI** integration.

Rationale:

- Establishes a **deterministic**, **log-grounded** detector path with **no** hidden gameplay until a future subphase defines **apply** policy and ordering.

Caveat:

- **One** rule in **one** aggregator file; **not** consumed by runtime yet; future detectors may need split modules or richer event models.

## 2026-04-30 — Manual detector candidate consumption (Phase 3.4h)

Decision:

- **`ProgressCandidateFilter.for_current_player`** ([progress_candidate_filter.gd](../game/domain/progress_candidate_filter.gd)) keeps only detector candidates whose **`actor_id`** equals **`turn_state.current_player_id()`**; **does not** call **`CompleteProgress.validate`** — **`GameState.try_apply`** remains authoritative.
- **`SelectionController`**: **`KEY_H`** applies the **first** filtered candidate via **`try_apply`**; **no** **`scenario`** / view churn; **`turn_label`** / **`log_view`** refresh on **accept**; **no** **`LegalActions`** / **AI**; **no** auto-apply loop.

Rationale:

- Respects the **current-player** gate for **`complete_progress`** while still exercising **3.4g** detector output from the editor; smallest manual bridge before any start-of-turn / after-action policy.

Caveat:

- **First** candidate only; non-current players must take their turn (or use future policy) before their detector row applies via this path; **`ProgressDetector`** remains unchanged.

## 2026-05-01 — Faction / custom-civ identity model (Phase 3.5a)

Decision:

- Add **[FACTION_IDENTITY.md](FACTION_IDENTITY.md)** as the **docs-only** identity checkpoint for **predefined civilisations** and **custom civilisations**.
- **Predefined civilisations** are **curated presets** of the **same trait system** **custom civilisations** use.
- **Trait budget** is **normally shared**; **curated prototypes** may **temporarily violate** budget only with **explicit `notes`** in the profile.
- **Prototype / generated art** is **allowed for internal testing**; policy is documented in **`FACTION_IDENTITY.md`**.
- **`ART_DIRECTION.md`** is **deferred** until actual asset work begins.

Rationale:

- Locks **identity vocabulary** before faction registries, trait math, UI, or asset pipeline.
- Supports **fast curated playtesting** and long-term **custom-civ** replay value.
- Keeps **playful examples** useful as **test vectors** without making them canon.

Caveat:

- **No** trait costs, **no** gameplay wiring, **no** AI / `LegalActions` / `GameState` changes.
- **Prototype factions** and **toy examples** are **not final canon**.
- **Generated-art** language is **internal-prototype guidance**, not a final commercial-release policy.

## 2026-05-01 — Debug FactionDefinitions seed (Phase 3.5b)

Decision:

- Create **`faction_definitions.gd`** rather than **`civilization_definitions.gd`**.
- Include **exactly three** non-canonical debug rows.
- Use **ASCII** ids and **Swedish-character** display names.
- Keep **`profile_type`** and **`canon_status`** as **separate** fields.
- Store **`trait_ids`** as **forward references** only (**no** **`TraitDefinitions`** validation).
- **`visual_identity`** is **metadata only**; **no** asset paths.
- **No** gameplay wiring.

Rationale:

- Mirrors existing **content-registry** pattern (`RefCounted`, static accessors, deep copies).
- Provides **demo/playtest** profiles without making them canon.
- Tests whether the **trait-composition vocabulary** can express memorable identities.

Caveat:

- **No** **`TraitDefinitions`** registry exists.
- **No** player/faction assignment.
- **No** trait costs or balance math.
- **No** serious prototype factions are shipped in the registry yet.

## 2026-05-01 — Prototype faction-banner visual slice (Phase 3.5d)

Decision:

- Use **Phase 3.5d** rather than **Phase 4** for a **tiny banner-only** prototype slice.
- Add **exactly three** non-final prototype banners for the existing **debug** faction rows.
- Keep assets under **`game/assets/prototype/`**.
- Add **`FactionAssetPaths`** (**pure string** mapping) rather than an asset **registry** (no **JSON** / **`.tres`**).
- Add **F1** **`FactionBannerGallery`** debug overlay; **missing-image** fallback is **required**.
- **No** gameplay wiring or player assignment.

Rationale:

- Banners give **high identity value** for **low implementation cost**.
- They visualize **3.5b** data without locking **terrain** / **unit** / **HUD** style.
- Prototype assets can be **replaced** later.
- **F1** gallery is an **internal-testing** hook without a real HUD pass.

Caveat:

- **Not** final art.
- **Not** a Steam / release asset decision.
- **No** **`ART_DIRECTION.md`** yet.
- Generated / prototype images must remain **replaceable**.
- **Phase 4** and **Phase 6** still own broader visual direction and final identity.

## 2026-05-01 — Faction identity scope cleanup (Phase 3.5e)

Decision:

- **3.5a** **explicit non-goals** are **explicitly scoped** to **3.5a** (the original **docs-only** checkpoint) in **`FACTION_IDENTITY.md`**.
- **Later 3.5 subphases** may add **explicitly scoped** prototype assets, **debug** presentation, or registry slices without contradicting **3.5a**’s historical constraint.
- **3.5d** remains the intentional slice for **non-final** prototype **banners**, **F1** **`FactionBannerGallery`**, **replaceable** assets, and **no** gameplay dependence on pixels — **not** a **Phase 4** visual pass and **not** final art.

Rationale:

- Avoids a **documentation contradiction** after **3.5d** added prototype PNGs and **F1** overlay while an unscoped list still read like a global “no assets / no UI” rule.

Caveat:

- **No** new product feature: **documentation-only** change (**no** code, **no** tests, **no** assets in **3.5e**).
- **No** final art commitment; **no** **`ART_DIRECTION.md`**; **Phase 4** and **Phase 6** boundaries unchanged.

## 2026-05-01 — Visual direction checkpoint (Phase 4.0)

Decision:

- Add **`docs/VISUAL_DIRECTION.md`** as the **prototype visual direction** source of truth for **Phase 4.1–4.5**.
- **Phase 4.0** is **documentation-only**: **no** code, assets, tests, scenes, or UI implementation.
- **`RENDERING.md`** remains the **current implementation-state** doc; **`VISUAL_DIRECTION.md`** holds **intent** until subphases ship pixels.
- Adopt a **hybrid** direction: **stylised painterly / parchment-map** terrain language plus **strong icon overlays** for units, cities, and feedback — **not** photorealism or final-release polish.
- **F1 `FactionBannerGallery`** and similar surfaces stay **debug** unless a future phase explicitly promotes them.
- **Final** lore, aesthetics, naming, and **IP** review remain **Phase 6**; **no** Steam or commercial release asset policy in **4.0**.

Rationale:

- Enters **Phase 4** deliberately after **3.5** identity and prototype-banner work — coherent rules before terrain/unit/city/HUD/camera slices.
- Separates **direction doc** from **implementation doc** to reduce drift and scope creep.

Caveat:

- **Palette and contrast** in **`VISUAL_DIRECTION.md`** are **intent-only** until **4.1**; concrete RGB belongs in implementation + **`RENDERING.md` updates**, not premature locking in **4.0**.

## 2026-05-01 — Asset request workflow for prototype visuals

Decision:

- Future **Phase 4** visual work should **prefer** an **Asset Request Pack** workflow for **non-trivial** prototype art. The implementation agent may request a **minimal** asset set, but should **not** autonomously generate **painterly / illustrative** assets unless **explicitly allowed** by the phase prompt.

Rationale:

- Keeps visual production **reviewable**, **provenance-friendly**, and aligned with the **constrained-implementer** process. Reduces risk that prototype art **silently expands** phase scope or is **mistaken** for final / canonical art.

Consequences:

- **`VISUAL_DIRECTION.md`** owns the **asset request workflow** and **Asset Request Pack** checklist.
- **Trivial programmatic placeholders** remain allowed when **explicitly in scope**.
- **Non-trivial** terrain, unit, city, faction, HUD, or mockup assets should **normally** be **requested first**.
- **Implementation reports** must list **all** created / imported assets and provenance.

## 2026-05-01 — Terrain readability polish (Phase 4.1)

Decision:

- Refine **terrain** fills in **`MapView._terrain_to_color`** only: **PLAINS** `Color(0.74, 0.67, 0.52)`, **WATER** `Color(0.28, 0.46, 0.62)` for clearer **land vs water** and **parchment-map**-style land per **[VISUAL_DIRECTION.md](VISUAL_DIRECTION.md)**.
- **Programmatic** colours only — **no** textures, **no** Asset Request Pack, **no** **`HexMap`** or rules changes.

Rationale:

- **Phase 4.1** scope is **palette/readability** first; avoids asset pipeline while improving map coherence.

Caveat:

- Values are **prototype** documentation in **`RENDERING.md`**, not a final shipping palette; **Phase 6** and later art passes may replace them.

## 2026-05-01 — Unit marker readability (Phase 4.2)

Decision:

- **`UnitsView`** markers: stronger **owner** fills, **dark rim**, **`type_id`** first-letter **glyph** (`ThemeDB.fallback_font`), **white halo** when **`selection`** matches — **programmatic** only, **no** sprites or imports.
- **`main.gd`** wires **`units_view.selection`**; **`SelectionController`** calls **`units_view.queue_redraw()`** on selection change so the halo stays in sync (**presentation** only).

Rationale:

- Improves **owner / type / selected** read on **Phase 4.1** terrain without changing **Unit** or **`UnitDefinitions`**.

Caveat:

- Colours and **glyph** convention are **prototype**; multiple types may share a letter until **`type_id`** vocabulary grows.

## 2026-05-01 — Map display scale (Phase 4.2a)

Decision:

- Double **presentation** hex size by setting **`HexLayout.SIZE`** from **32.0** to **64.0** (circumradius). **`MapView.hex_tile_size`** default updated to **64.0** for consistency (**export** only; drawing uses **`layout`**).
- **No** `Camera2D` zoom, **no** input pan/scroll, **no** domain **`HexCoord`** / **`HexMap`** or movement rule changes — all views and **`SelectionController`** hit radii derive from the same **`HexLayout`**.

Rationale:

- In-app map read too small; a single shared layout constant scales **terrain**, **cities**, **selection**, **units**, and **click mapping** together.

Caveat:

- **Viewport fit** / cropping is unchanged; **Phase 4.5** or a narrow layout follow-up may address camera or fit without conflating with this **scale** tweak.

## 2026-05-02 — Phase 4.3a marker request pack committed to docs

Decision:

- Record the **approved Phase 4.3a** prototype **map marker icon** specification in **[ASSET_REQUEST_PACKS/PHASE_4_3A_MARKER_SET.md](ASSET_REQUEST_PACKS/PHASE_4_3A_MARKER_SET.md)** (three **512×512** transparent PNGs; paths under `game/assets/prototype/map_markers/`).
- Reflect **generation feedback:** overall markers **lighter** than dark sepia; **muted natural** accent palette (warm stone, ochre, muted clay red, olive, desaturated blue-grey, leather brown) — **not** monochrome brown only; **non-glossy**, painterly **parchment-map** family.
- **Warrior** icon = **first/basic melee**: **club / wooden cudgel / simple wooden shield / leather or fur** hints — **no** metal armour, **no** helmet crest, **no** spear-dominant pose; avoids reading as organized infantry or **Bronze-Armed Warrior**-style content.

Rationale:

- Centralises the request pack in-repo; aligns art brief with **primitive `warrior`** identity and readability learnings from the first draft.

Caveat:

- **Superseded by implementation:** icons are wired in **Phase 4.3b**; see follow-on **DECISION_LOG** entry and **`game/assets/prototype/map_markers/PROVENANCE.md`**.

## 2026-05-02 — Prototype map marker icons wired (Phase 4.3b)

Decision:

- **`CitiesView`** and **`UnitsView`** **`load()`** prototype **PNG map marker icons** from **`game/assets/prototype/map_markers/`** (**`city_marker.png`**, **`unit_settler_marker.png`**, **`unit_warrior_marker.png`**); **neutral texture** **`modulate`**, **programmatic** **owner** accents / **rim** / **selection halo**; **diamond** / **Phase 4.2** circle+glyph **fallback** when **`load()`** fails or **`type_id`** unknown.
- **`PROVENANCE.md`** in that folder documents external (**ChatGPT** / image generation) origin and **prototype-only** status.

Rationale:

- Implements **[PHASE_4_3A_MARKER_SET.md](ASSET_REQUEST_PACKS/PHASE_4_3A_MARKER_SET.md)** without changing **domain** or **hit-testing**.

Caveat:

- **512×512** sources scaled in-world via **`city_icon_height_ratio`** / **`unit_icon_height_ratio`**; tune per viewport — **not** final art.

## 2026-05-02 — Map scale + marker alpha repair (Phase 4.3c)

Decision:

- Raise **`HexLayout.SIZE`** **64.0 → 128.0** and **`MapView.hex_tile_size`** default **128.0** so terrain, cities, units, selection, and **hit radii** share one **global** presentation scale (icon **height ratios** unchanged vs hex).
- **Marker PNGs** inspected: **PNG** **color type 2** (**RGB**, no **alpha**) — **white** squares were **asset-format** (opaque background), not **`draw_texture_rect`**. **`MarkerTextureUtil.load_marker_icon`** converts to **RGBA** and keys pixels near **top-left** background to **transparent** (epsilon **~0.09**); **true RGBA** re-exports remain the **best** fix.

Rationale:

- Live map still read small at **SIZE 64** on test displays; **RGB** sources explained **alpha** failure.

Caveat:

- Background keying can punch holes if **icon** pixels match **corner** colour; prefer **RGBA** **PNG**s when refreshing art.

## 2026-05-02 — Viewport fit + marker ratios (Phase 4.3d)

Decision:

- **`project.godot`** default **`viewport` 1600×1000** so **`HexLayout.SIZE` 128** prototype scenarios show with less edge clipping — **window** sizing only, **not** zoom/pan/`Camera2D`.
- **`unit_icon_height_ratio`** default **0.60**, **`city_icon_height_ratio`** default **0.80** — marker detail/readability; **`SIZE`** stays **128.0**.

Rationale:

- Separates **viewport real estate** from hex world scale; icon ratios track **hex height** without changing layout math or hit-test **semantics**.

Caveat:

- **F11** fullscreen / multi-monitor still user-dependent; **Phase 4.5** may add camera/fit later.

## 2026-05-02 — Play-area 1.5× + clean markers (Phase 4.3f)

Decision:

- **`project.godot`** default viewport **2400×1500** (**1.5×** **1600×1000**).
- **`unit_icon_height_ratio`** **0.70**, **`city_icon_height_ratio`** **0.90**.
- **UnitsView** / **CitiesView:** remove **circular** icon **frames**, unit **selection halo**, owner **under-circle**; **SelectionView** hex overlay carries **selection** read for units.

Rationale:

- More **play area** without **zoom**; larger icons; avoids **redundant** rings now that **hex** highlight is sufficient.

Caveat:

- **Fallback** unit marker is a **filled disk** (not a “frame”); **true RGBA** PNGs still preferred per **PROVENANCE**.

## 2026-05-02 — Map layer origin / top padding (Phase 4.3g)

Decision:

- **`main.gd`** **`MAP_LAYER_ORIGIN`** = **`Vector2(400, 428)`** (**+128** **Y** vs **`(400, 300)`**); **`_ready()`** sets **`position`** on **MapView**, **CitiesView**, **SelectionView**, **UnitsView**, **SelectionController** — shared **Node2D** origin, **not** **`HexLayout`** math change.

Rationale:

- Top hex row clipped at viewport top; one **vertical** **screen** offset keeps layers and **`SelectionController.to_local`** aligned.

Caveat:

- Future **map-root** node could consolidate five assignments; **Phase 4.5** camera may revisit framing.

## 2026-05-01 — Painterly terrain textures for PLAINS + WATER (Phase 4.1c)

Decision:

- **`MapView`** loads **`game/assets/prototype/terrain/plains_painterly.png`** and **`water_painterly.png`** in **`_ready()`**; **`_draw()`** maps each hex with **`draw_colored_polygon(..., uvs, texture)`** when the **`Texture2D`** resolves; otherwise **`_terrain_to_color`** flat fill. **`compute_draw_items`** still derives rows from **`map.coords()`** / **`terrain_at`** and includes **`terrain`** on each item for draw dispatch.

Rationale:

- **Prototype** land/water read without changing **`HexMap.Terrain`** or rules; **UV** mapping from hex **AABB** keeps fills **cell-local**.

Caveat:

- **Not** shipping art; **`PROVENANCE.md`** documents external generation; per-cell **AABB** UVs were a **minimal** first fit — **Phase 4.1d** replaces them with **world-anchored** UVs for continuity.

## 2026-05-01 — World-anchored terrain UVs (Phase 4.1d)

Decision:

- **`MapView`**: **`uv = (corner.x, corner.y) / terrain_texture_world_scale`** (layout space, default scale **512**); **`texture_repeat = TEXTURE_REPEAT_ENABLED`** for **`draw_colored_polygon`** textured path. **Fallback** flat fill unchanged.

Rationale:

- Reduces **per-hex** texture **stamp** while keeping **hex clip** and **`terrain_at`** only.

Caveat:

- **Seamless** tiling still depends on **source PNG** edges; **coast blending** remains deferred.

## 2026-05-01 — Linear texture filter for map markers (Phase 4.3h)

Decision:

- **`UnitsView`** and **`CitiesView`**: **`texture_filter = TEXTURE_FILTER_LINEAR`** in **`_ready()`** for **`draw_texture_rect`** marker paths. **`MapView`** unchanged.

Rationale:

- **512×512** icons drawn **smaller** in world space minify **cleaner** than default **nearest** / inherited sampling; **scoped** to marker **CanvasItems**.

Caveat:

- **Heavy** minification can still **soften** edges; **mipmaps** not enabled (2D **`draw_texture_rect`** path; **linear** is the minimal fix).

## 2026-05-01 — True-alpha map markers + mipmapped downscale (Phase 4.3i)

Decision:

- **`city_marker.png`**, **`unit_settler_marker.png`**, **`unit_warrior_marker.png`**: verified **512×512** **PNG** **RGBA8** (corners **alpha 0**); **`UnitsView`** / **`CitiesView`** load via **`ResourceLoader.load`** — **no** **`MarkerTextureUtil`** keying. **`texture_filter`** **`LINEAR_WITH_MIPMAPS`**; **`mipmaps/generate=true`** on **those three** **`.import`** files only.

Rationale:

- **True** **RGBA** **alpha** removes keyed-edge artefacts; **mipmaps** + **linear** improve **minification** vs **base mip** alone.

Caveat:

- **`MarkerTextureUtil`** retained for **hypothetical** **RGB** sources; terrain **imports** untouched.

## 2026-05-01 — Prototype raster import quality standard (Phase 4.3j)

Decision:

- **Docs-only** steering: **[VISUAL_DIRECTION.md](VISUAL_DIRECTION.md)** adds a **default** **Prototype raster import quality standard** (true **RGBA** when transparency is required, **direct** **`Texture2D`** load, **scoped** mipmaps/filter where appropriate, **runtime keying** only as **temporary** **RGB** repair, verification checklist, **explicit** exceptions). **[RENDERING.md](RENDERING.md)**, **[PHASE_PLAN.md](PHASE_PLAN.md)**, marker **Asset Request Pack** updated for alignment.

Rationale:

- **Lock in** **4.3i** outcomes so future **Asset Request Packs** and implementers treat **alpha quality** as **contract**, not **rendering debt**.

Caveat:

- Category-specific **import** details still **evolve** per asset type; policy allows **ARP**-documented **exceptions**.

## 2026-05-01 — LogView lower band (Phase 4.4a)

Decision:

- **`main.tscn`** **`LogView`** **`Label`**: **y** **1220–1475** (default **2400×1500**) — clears **hex** **overlap** from prior **~480–720** band; **`MAP_LAYER_ORIGIN`**, **`log_view.gd`**, and **ActionLog** behaviour unchanged.

Rationale:

- **Debug** log remains **readable** in a **lower HUD** strip without **obscuring** **map** **content**.

Caveat:

- **Larger** maps / future **camera** may need another pass (**Phase 4.4+**).

## 2026-05-01 — Terrain procedural detail overlay (Phase 4.1e)

Decision:

- **`MapView`**: after **base** **textured** or **flat** hex fill, **deterministic** low-alpha **procedural** marks — **PLAINS:** **specks** + short **strokes**; **WATER:** light **ripple** **lines**; **`_terrain_detail_hash(q, r, salt)`** only. **No** new **terrain** types; **no** **2.5D** **occlusion** stack.

Rationale:

- **Visual** **life** without **domain** or **asset** churn; preserves **4.1d** **world** **UVs** and **existing** **PNGs**.

Caveat:

- Marks are **not** **clipped** to the **hex** **polygon** (kept **small** + **inward**); **future** **cover** **terrain** stays **documented** in **[VISUAL_DIRECTION.md](VISUAL_DIRECTION.md)** only.

## 2026-05-01 — Map layer tilt Y + unit icon foot offset (Phase 4.5a)

Decision:

- **`MAP_LAYER_TILT_Y`** **`0.85`** — shared **`Vector2(1.0, tilt_y)`** on **`MapView`**, **`CitiesView`**, **`SelectionView`**, **`UnitsView`**, **`SelectionController`** (**`main.gd`** + **`main.tscn`** mirror). **`Main`** has **no** layer scale.
- **`unit_icon_foot_offset_ratio`** **`0.20`** — **textured** unit icons only: **foot** **`world.y + HexLayout.SIZE * ratio`**, rect top at **`foot_y - icon_side`**; **cities** unchanged (**center**); **fallback** disk unchanged.

Rationale:

- Cheap **faux** **perspective** without **Camera2D** or **domain** changes; **`to_local`** stays consistent because **`SelectionController`** shares the **same** transform as drawn layers.

Caveat:

- **Hex** **center** vs **visual** **foot** for **icons** can diverge from **disk** **hit** **radius** (**unchanged**); future **Phase** **4.5+** may refine **picking** if needed.

## 2026-05-02 — Hex-owned foreground composition (Phase 4.6e)

Decision:

- **`TerrainForegroundView`** **foreground** is **hex-owned**: **deterministic** **main** + optional **secondary** from **`PlainsForestScript.cell_mix`** (**salts** **4000–4099**), **`anchor_pres`** = **`MapCamera.to_presentation(layout.hex_to_world(q,r))`**, **`base` = `HexLayout.SIZE × perspective_scale_at(world_center)`** for all **sizes**/ **offsets**. **Normal** path **does** **not** read **unit** occupancy. **City** hexes **omit** **main** **clump** only (**`scenario.cities_at(coord)`**). **`enable_unit_occlusion_test`** **default** **false**; **`_draw_unit_forest_occluder`** stays **debug**/ **test** **only**.

Rationale:

- **Stable** vegetation **independent** of **unit** **movement**; **overlap** **calibrated** to the **foot-contact** **region** (**`UnitsView`** **pivot** **convention** **unchanged**) so **mass** can **read** as **foreground** over **feet**/ **lower** **legs** without **tracking** **units**.

Caveat:

- **Still** **not** **`Terrain.FOREST`** / **not** **cover** **rules** — **procedural** **decoration** on **PLAINS** only.

## 2026-05-02 — Forest foreground visibility calibration (Phase 4.6f)

Decision:

- **`TerrainForegroundView.forest_front_opacity`** default **0.62** → **0.85**; **main**/**secondary** per-primitive **alpha** multipliers **slightly** **increased** (**circles** / **polygon**) with **same** **RGB** bands — **evaluative** pass so **clump** **geometry** and **overlap** **read** clearly. **`forest_back_opacity`** **unchanged** (**0.85**). **No** changes to **salts**, **placement** **formulas**, **`forest_density_ratio`**, **city**-**skip**, or **hex**-**ownership** **model**.

Rationale:

- **4.6e** **structure** was **plausible** but **too** **transparent** to **verify** **foot**-zone **calibration** and **readability** tradeoffs **in** **editor**.

Caveat:

- **Final** **shipping** **look** may **lower** **opacity** again or **move** to **raster** **forest** (**4.3j**); this phase is **not** a **commitment** to **permanent** **brightness**.

## 2026-05-02 — Forest raster overlays — PLAINS decoration (Phase 4.6g)

Decision:

- **`MapView`** / **`TerrainForegroundView`** draw **`res://assets/prototype/terrain/forest/forest_*_clump_0{1,2}.png`** (**preload** **`Texture2D`**) for **decorated** **PLAINS** when **`use_forest_asset_overlays`** (**default** **true**); **`PlainsForestScript.cell_mix`** salts **4100** / **4110–4112** for **variant** / **layout**; **`4.6e`** **4000–4099** **untouched**. **City** hexes: **skip** **front** **raster** only (**`scenario.cities_at`**) — **procedural** **secondary**-only; **back** **raster** still **draws**. **Procedural** **`_draw_plains_forest_*`** **preserved** for **`use_forest_asset_overlays = false`**. **Not** **`Terrain.FOREST`** / **not** **rules**.

Rationale:

- **Ship** **readable** **painterly** **masses** **aligned** to **pan**/ **zoom** while **keeping** a **deterministic** **debug**/**fallback** **path**.

Caveat:

- **Repo** paths are **`assets/prototype/terrain/forest/`** (not **`assets/terrain/forest/`**); **`main.gd`** **does** **not** **sync** **the** **two** **`use_forest_asset_overlays`** **flags** — **inspector** **must** **set** **both** **if** **toggling**.

## 2026-05-10 — Phase 5.1.9: automatic `controlled_fire` science + `ScienceCompletedPopup`

Decision:

- **`ProgressState`** adds **`science_progress`** and **`science_observation_flags`**. **`ScienceTick`** (**`controlled_fire`** only, **cost 6**) awards **+1** per owned city when the **owner ends their turn** (**after** **`ProductionTick`**, **before** **`TurnState` advance**), and a **one-time +4** when the **last log entry** is an **accepted `move_unit`** to a cell **on or adjacent** to **`scenario.lightning_tree_hex`**. At threshold, **`ProgressUnlockResolver.complete_progress`** runs and **`ActionLog`** records **`science_progress`** then **`science_completed`** (**`source: engine`**). **`ScienceCompletedPopup`** is **log-driven** and **presentation-only**; **`DiscoveryActionPanel`** **filters out** **`controlled_fire`**. **`KEY_H`** remains a **manual** **`CompleteProgress`** path when **`ProgressCandidateFilter`** still returns a candidate.

Rationale:

- **Science** completes **automatically** from play; the popup is **informational**, not a gate. **`DiscoveryActionPanel`** stays available for **future** non-science events.

Caveat:

- **Single-target** prototype — **no** **`SelectScience`**, **no** multi-science tree UI.

## 2026-05-17 — Slice C8 cloud boot: loading gate + no silent hotseat fallback

Decision:

- When cloud client mode is active, **`Main`** shows a **blocking overlay** from bootstrap until the **first** server snapshot is **adapted**, **`_wire_play_session`** completes, and **`_refresh_presentation_after_cloud_snap`** runs; gameplay input is suppressed (**Esc** / **F1** allowed). If **`POST /v1/matches`** or snapshot wiring fails, the overlay shows an **error** and the scene does **not** automatically re-run **local hotseat** wiring ( **`main.tscn`** defaults **`use_cloud_server`** to **off** so editor/tests complete **`_ready`** synchronously).

Rationale:

- Avoids presenting **local prototype** map as **interactable** while the server session is still starting, and avoids **misleading** recovery when the authority backend is down.

Caveat:

- **Retry / quit** from the stranded overlay is **not** implemented; player relaunches the scene or project.

## 2026-06-01 — Slice C9 cloud reconnect via GET /v1/matches/{id}

Decision:

- When **`Main.cloud_match_id`** or env **`EOM_CLOUD_MATCH_ID`** is non-empty, the Godot cloud client **skips** **`POST /v1/matches`**, binds **`CloudSession.match_id`**, and loads state via existing **`GET /v1/matches/{id}`** (same **`{match_id, snapshot, revision, state_hash}`** envelope as create). Empty match id preserves create-on-boot. Reconnect failure uses the same **stranded overlay** as create failure — **no** silent local hotseat fallback. Successful create logs **`match_id`** with a reconnect hint.

Rationale:

- Lets developers resume an in-progress authority match without new server endpoints, event replay, or polling.

Caveat:

- **No** desync recovery beyond the GET snapshot; **no** live presence or websocket refresh in this slice.

## 2026-06-02 — Slice C14a local cloud credential store (Godot client only)

Decision:

- Cloud match credentials are persisted in **`user://cloud_matches.json`** as plaintext JSON (**version 1**, array of `{server_url, match_id, actor_id, seat_token, is_host, last_seen_status, last_seen_revision, label, updated_at}`). Helper: **`game/cloud/cloud_credential_store.gd`**.
- **Conservative resolution:** **`EOM_CLOUD_SEAT_TOKEN`** / inspector token override saved store; saved token is used only when a **known `match_id`** is provided (env/inspector/export) and token is empty. **No** auto-resume of the latest saved match without explicit match id or future lobby selection.
- **`Main`** saves credentials after successful create/reconnect bootstrap and updates **`last_seen_revision`** after snapshot apply / accepted POST responses. **`last_seen_status`** remains **`unknown`** until C14b server staging metadata exists.

Rationale:

- Removes dev friction for reconnect while keeping C13a authority and hotseat paths unchanged; foundation for C14c lobby without server or API changes in this slice.

Caveat:

- **Alpha-grade local plaintext** — not suitable for production secrecy; no keychain/encryption in C14a.

## 2026-06-02 — Slice C14b server lobby list + open seat claim

Decision:

- New matches write **`meta.json` schema_version 2** with **`status: staging`**, **`created_at`**, **`scenario_id`**, and **`seats[].claimed`**. **`GET /v1/matches`** lists token-free summaries (directory scan); **`POST .../seats/{actor_id}/claim`** returns only the claimed seat token.
- **C14b does not** add **`POST /start`** or reject **`POST /actions`** while staging — preserves create-then-play and C13a token gate until **C14d**.
- **Legacy:** no-**`meta.json`** dirs omitted from list; permissive actions unchanged. **C13 meta v1** treated as **`ongoing`**; claim returns **`match_not_in_staging`**.

Rationale:

- Open alpha lobby discovery without accounts or invite codes; Godot lobby UI deferred to **C14c**.

Caveat:

- Public staging matches are joinable by any client with server access; no rate limiting or private matches.

## 2026-06-02 — Slice C14c Godot cloud front door / lobby UI

Decision:

- **`run/main_scene`** is **`cloud_front_door.tscn`**. **`BootIntent`** (static RefCounted, not autoload) passes mode/url/match/token into **`main.tscn`**. **`EOM_CLOUD_CLIENT=1`** skips the front door for dev/headless tests that load **`main.tscn`** directly.
- Front door uses C14b **`GET /v1/matches`** + **`POST .../claim`** and C14a credential store; lobby rows are token-free in the UI.

Rationale:

- Replaces env-var-only cloud entry for normal play while preserving test and dev override paths.

Caveat:

- No **`POST /start`**, no staging action gate, minimal layout only; lifecycle enforcement deferred to **C14d**.

## 2026-06-02 — Slice C14c.1 local saved-match labels

Decision:

- **Saved list** = **`entries_for_server`** (local credentials with **`seat_token`** only). **Open staging list** = server **`GET /v1/matches`** — kept as separate UI sections.
- **`label`** in **`user://cloud_matches.json`**; auto **Match N** defaults; naming **`Window`** after create/claim; **Rename** + **Resume** buttons on saved list (select row first).

Rationale:

- Usable resume UX without server match titles or shared names.

Caveat:

- Labels are per-computer only; other players do not see them until a future shared-title feature.

## 2026-06-02 — Slice C14b.1 / C14c.2 server display_name + host rename

Decision:

- **`display_name`** in **`meta.json` v2**; server default **`Match {short_match_id}`**; **`PATCH /v1/matches/{id}/display-name`** (host token only). Lobby list and create/claim responses expose **`display_name`** without tokens.
- Godot saved/open rows prefer server name; local **`label`** is cache; host **Rename** uses **PATCH** + lobby resync to fix revert.

Rationale:

- Shared lobby titles for alpha without accounts; local-only labels were invisible to other players and reverted on refresh.

Caveat:

- No private/invite titles; non-hosts cannot rename; GET single-match snapshot unchanged.

## 2026-06-02 — Slice T2 validation policy checkpoint

Decision:

- Document in **`docs/TESTING.md`** and **`docs/VALIDATION_CHECKLIST.md`** that agents and implementation prompts should default to **`slice`** profiles during work and in final reports; **`full`**, **`cloud`**, and **`presentation`** run only per explicit user request or release/deploy/large-refactor checkpoints.
- Cursor skill/rules reference the same policy in post-implementation validation reporting.

Rationale:

- T1 test profiles are underused when every slice report runs broad suites; focused iteration should match focused tests.

Caveat:

- **`full`** remains the runner default when no args are passed; humans and deploy scripts may still use it intentionally.

## 2026-06-03 — Slice C14d-dev local cloud credential profiles

Decision:

- Optional env **`EOM_CLOUD_PROFILE`** selects a separate Godot credential file: default **`user://cloud_matches.json`**; profile **`A`** → **`user://cloud_matches_A.json`**. Profile names are trimmed and sanitized (alnum, `_`, `-`; other chars → `_`). **`cloud_credential_store.gd`** resolves paths via **`resolved_store_path()`** / **`_effective_store_path()`** for all default-path I/O.
- Dev/test only: no product UI; **`EOM_CLOUD_DEBUG=1`** logs profile + store path once at front door/staging startup (no tokens).

Rationale:

- Two Godot instances on one machine need isolated saved credentials for async two-player staging validation without separate OS users.

Caveat:

- Plaintext JSON per profile on the same machine; not a security boundary—convenience for local multi-client testing only.

## 2026-08-07 — Client arrival gate is pacing-only; on-entry outcomes must be server-atomic or server-owned pending state

Decision:

- **N7f.1** adds a deterministic **client arrival gate**: after an accepted `move_unit` with a usable snapshot, further LOCAL input (picks, End Turn, destination rows, legality fetches) waits until the moved unit's real visual arrival (`WorldUnitsView.unit_arrived`, exactly once per completed glide). The accepted snapshot and the authoritative root anchor always apply immediately — gameplay state is never delayed by animation.
- **Permanent client/server boundary rule:** the arrival gate controls **pacing and visibility only**. Any mandatory future on-entry outcome a unit must resolve when entering a tile (events, encounters, captures) must be resolved **atomically by the server together with the movement itself**, or represented as **server-owned pending interaction state** served like any other authoritative state. The client gate must never be the sole anti-skip enforcement.

Rationale:

- A polished client cannot allow a second move to be submitted mid-walk (skipping the intended arrival moment), but a client-side lock is trivially bypassable (modified client, direct API calls) and therefore can never carry rules authority — consistent with the locked server-authoritative direction (client renders/submits exact served rows only).

Caveat:

- Rejections, transport failures, accepted-without-snapshot responses, non-move actions, gated-unit removal, turn loss, and different-revision snapshots must (and do) resolve the gate without deadlock; reconnect/bootstrap never infers one.

## 2026-08-25 — Slice C1: external asset providers are a tooling boundary, and no automated check may accept an asset

Decision:

- External asset providers (image generation, image-to-3D, character auto-rig) are reached only through `tools/assetgen`, a **backend/tooling** package. Nothing under `tools/` is imported by the Godot client or the authority server, and provider credentials are read from the environment by that package alone. A provider outage, rate limit or bad generation can therefore never change a gameplay rule.
- Provider-specific knowledge is confined to `tools/assetgen/providers/`. The job model, manifests and CLI speak neutral task types (`text_to_image`, `image_to_image`, `image_to_3d`, `images_to_3d`, `character_autorig`), so a provider can be replaced without touching orchestration. No vendor noun appears in core code, manifest fields or command names.
- **Job identity is an idempotency key** over provider, task type, provider/model version, contract version, prompt hash, ordered input hashes, generation parameters and attempt id. A rerun that matches an existing task id resumes it; a genuinely new paid attempt requires an explicit `--force-new-attempt`. Signed provider URLs are not storage: a successful poll downloads immediately and records local paths plus SHA-256.
- **No network call happens without `--live`.** Free/read-only, paid, and destructive commands are separated, and `cancel` is only ever an explicit operator command — never part of retry, error handling or cleanup, because a cancelled task cannot be resumed.
- **Permanent rule — automated validation produces candidates, never approvals.** Structural analysis of a generated asset always reports `visual_status = PENDING_USER_REVIEW` and `production_approved = false`. Inferred equipment markers (`shield_grip`, `forearm_contact`, `shield_forward`) are **diagnostics** and never become runtime markers. A shield without a readable handle may not be classified as a hand-held shield.
- **Fail-closed gates.** A claim the tooling cannot verify (that a mesh is bipedal, that hands and legs are separated enough to rig) is reported `UNVERIFIABLE` and blocks the paid upload pending an explicit human waiver, rather than being assumed. An already-skinned or animated provider bundle is a motion source and is never valid auto-rig input; `include_fingers=true` is mandatory because the equipment pipeline grips with fingers.
- Blender is **not** part of any pipeline step. Diagnostic visualisation for human review lives in Godot (`game/presentation/diagnostics/shield_inspection_diagnostic.tscn`).

Rationale:

- Generative providers are non-deterministic and paid. Both properties are hostile to a rules engine: the same request can return different geometry, and a retry loop can spend money. Isolating them behind tooling with explicit spend gates keeps that non-determinism away from gameplay entirely.
- The specific failure this slice is defending against is an asset that *looks* correct and is not: a shield whose "handle" is painted, embossed or a shallow ridge reconstructs as a flat plate that can never be gripped. An automated check that accepted it would authorise a permanently broken interaction, so the machine measures and a human decides.

Caveat:

- C1 established the infrastructure only. No shield candidate was generated: no provider credentials are present in the environment, and the repository contains no canonical front reference of the shield as an object (only baked PBR texture maps, which reconstruct as a texture sheet rather than a shield). Both are recorded as blockers; nothing was fabricated.


## 2026-08-25 - Slice A2.10: per-unit hand fixtures are compiled from geometry, and a rejected hypothesis is never compilable

Decision:

- **The per-unit thumb surface evidence is compiled, not authored.** `game/presentation/equipment/hand_fixture_compiler.gd` derives the nail plate, volar pad, rest normals, rest-anchored winding, pad marker and bone-weight evidence from a rigged mesh plus an injected `family.bone_map(side)`. No human selects triangles, a nail surface, a pad, a volar side or a bone in a production run.
- **Classification may not rest on appearance.** Albedo, brightness and saturation are not sampled. Classification is carried by skin-weight dominance, surface topology and the hand's own anatomical directions; UV data is recorded only as an identity back-reference for bind sanity. The reference asset's right nail texture is practically absent, so an appearance heuristic would have to guess exactly where correctness matters most.
- **A thumb tip is a topological object, not a weight query.** Candidates are grouped into connected components and the tip is the component carrying both an opposed dorsal-radial nail face and a volar pad face. On the reference right hand, 30 dominance-qualified triangles form three components and only one is the thumb tip; averaging the other two - auto-rig weight bleed in unrelated UV regions - would corrupt both plate normals while still looking like a successful compile.
- **A patch must win by a margin.** Each plate must clear the best rejected candidate by a real margin, otherwise the selection is refused. Picking the "best" candidate out of a continuum is the manual judgement this slice removes, not an acceptable automation of it.
- **Pose calibration is not surface evidence.** The canonical thumb column and authored finger flexion moved to `power_grip_1h_calibration.gd` as interaction-policy data shared per grip profile. They are not derivable from geometry and must not be faked out of it; keeping them in the unit fixture would have forced the production path to keep loading the hand-authored oracle.
- **A previously rejected hypothesis is regression data, not fixture data.** The superseded A2.5 plate normals and the rejected A2.6 `tau = -90` pose stay with the reference fixture. A compiler cannot derive a rejected hypothesis from geometry, so the compiled artifact carries none, and the parity harness asserts that split explicitly instead of comparing the two paths on it.
- **The artifact is data with an identity.** Output is a versioned resource carrying compiler version, schema, source-mesh SHA-256, family id, per-side patches, per-structure confidence and a deterministic content hash over the evidence the engine consumes - excluding diagnostics and provenance, whose last digits drift with float accumulation order. A stale, foreign, hand-edited or uncertified-side artifact is refused by name, never degraded into another unit's fixture.
- **The compiler runs inside Godot as an automatic step.** It must see the geometry the renderer sees: the same importer, the same skin bind poses, the same CPU skinning the grip gates measure. Re-implementing that in Python would create a second, silently diverging notion of the mesh. `tools/assetgen/hand_fixture_ingest.py` drives it headless - no editor, no F6, no manual file nomination - and Blender remains absent from every pipeline step.
- **The left hand is classified, not compiled.** It fails `PAD_PATCH_AMBIGUOUS`: the best kept pad candidate clears the best rejected one by 0.051 against a 0.08 requirement. That is upstream of, and separate from, the known left T2/distal-station conflict, which is neither masked nor moved.

Rationale:

- The right-hand grip was already visually accepted, so the risk in automating it was silent regression: a compiler that produces plausible patches and a grip that is subtly wrong. The validation was therefore built as agreement with the accepted A2.7 oracle on the same mesh - identical triangle sets, rest normals to six decimals, a bit-identical pad marker - followed by the full existing 4x3 parity matrix, surface ground truth and yaw invariance through the compiled artifact with no gate or pose retuned.
- The negative regressions attack the derivation rather than the schema: radial and ulnar exchanged, a thumb chain mapped to bones carrying no distal skin, a thumb column taken from the other limb, a fingerless 24-joint provider rig, inverted winding, nail and pad swapped, both plates declared on the same side, another hand's patches, and unbound triangle indices. Each is refused by name, and a tampered artifact that passes compilation still fails the grip ground truth - so a compiler PASS cannot launder a bad grip.

Caveat:

- Stage is **CALIBRATING**, not BATCH_CERTIFICATION and not PRODUCTION_CERTIFIED. One reference rig compiles correctly; multi-unit onboarding is untested and the left hand has no certified compiled fixture. `certification_stage()` refuses to report a single certified unit above CALIBRATING so a report cannot quietly upgrade the claim.


## 2026-08-26 - Slice A2.11: an artifact may not vouch for itself, and a compiler PASS is not an accepted asset

Decision:

- **Three identity levels are separate, named and all enforced.** *Source mesh identity* (is this the mesh that was compiled, and the one being posed now), *fixture semantic identity* (is this payload exactly what the compiler produced), and *acceptance result* (does this mesh + fixture + policy actually grip). A2.10 conflated them: a valid `content_hash` was in practice treated as an acceptance. A valid content hash now says nothing about which mesh the artifact belongs to or whether the grip passes, and each level fails with its own class.
- **Content identity is canonical, not coarsely quantised.** The A2.10 hash differed between a test context and a separate headless run on the same GLB because geometry was derived in world space from the achieved pose, so ancestor scale and the scene's current pose leaked into the hashed floats. The fix is a canonical compile context: geometry in skeleton space, the whole skeleton pinned to rest for the duration of the compile, and one declared precision (`IDENTITY_QUANTUM = 1e-6`) applied to the values **as stored** so the hashed representation is the one the engine runs on. Raising the quantum until the reference test turned green was explicitly rejected as a fix.
- **The hash covers the whole payload by default.** Everything except `content_hash` itself and `source_asset` (declared provenance) is inside the identity - patches, winding, rest normals, markers, confidence, family id/version, bone-map digest, schema, compiler version, calibration id/version and source-mesh identity. Enumerating an allow-list of hashed fields is what let behaviour-affecting data sit outside identity; the default is now inclusion.
- **Live-mesh binding is mandatory and happens first.** `CompiledHandFixture.from_artifact()` refuses an empty expected mesh identity (`FIXTURE_MESH_IDENTITY_REQUIRED`) instead of treating `""` as "skip the check", the expected identity is derived from the asset (`Compiler.mesh_identity_of_asset()`) rather than read back out of the payload being verified, and `EquipmentAssembler.assemble()` verifies it against the `MeshInstance3D` it is about to pose before any pose, socket or geometric bind sanity. A wrong-mesh artifact therefore fails as `FIXTURE_MESH_HASH_MISMATCH` rather than surfacing later as a confusing geometric mismatch. No fallback to the authored oracle, no generic default fixture, and no Uthana hash duplicated into a composition.
- **The ingestion chain has a real owner.** `tools/assetgen/rig_ingest.py` owns import → family resolution → compile → artifact integrity → mesh binding → bind sanity → grip ground truth → machine-readable verdict, is reachable as `python -m tools.assetgen ingest-rig` and from the autorig download path, and runs the real `EquipmentAssembler` rather than a certification copy. A tool that only its own test invokes is not a pipeline step.
- **Only an accepted chain publishes.** The certification writes to a staging path; the artifact is copied to the location a unit composition loads only when the whole chain is ACCEPTED. A rejected artifact is kept for traceable diagnostics and can never become an accepted fixture by sitting in the right place.
- **The exit protocol is unambiguous:** `0` fully accepted, `2` expected classified asset/fixture FAIL with a named domain error class, `1` infrastructure/process/protocol/tooling error. A fingerless rig is `2` + `HAND_SKELETON_INCOMPLETE`, never a generic step failure, because "this asset's hand cannot be certified" and "the tool broke" are different facts. A missing toolchain emits a machine-readable report with exit 1 instead of a traceback.
- **Bone-name spelling belongs to the skeleton family.** The family declares its alias prefixes and resolves canonical names against the actual skeleton; the pipeline establishes the import representation itself with `--headless --import`. No `mixamorig_*` or Uthana name enters the generic compiler, and an editor visit is not part of the chain.
- **`MIN_CLASSIFICATION_MARGIN` is CALIBRATING data, not anatomy.** 0.08 was raised from 0.05 during the reference implementation and the left reference's rejection is decided by 0.0511 - it fails *because* the threshold sits above that value. Two hands on one rig are not species-wide evidence, so the value moved to the versioned `hand_fixture_compiler_calibration.gd`, is injected, and its id/version are inside the artifact hash. It was not changed to admit more assets.

Rationale:

- The forensic review's two blockers were both of the same kind: a check that looked strong but could not fail. An identity that varies with the caller's scene cannot detect a stale artifact, and a mandatory mesh binding that accepts `""` is optional. Both were therefore fixed at the root - the compile context and the required argument - rather than by loosening a threshold or adding a second, weaker check.
- The regressions were built to fail if the fix were cosmetic: the identity test starts a **separate Godot process** running the real ingestion chain and compares its hash with the in-process one, and the sabotage test rehashes a tampered artifact **correctly** after replacing `source_mesh_sha256`, so it is internally valid and can only be caught by level 1. Recompiling twice in one process would have proven nothing.
- Breadth over the eight existing humanoid GLBs was run to check that classifications are truthful, not to certify: one asset is ACCEPTED (exit 0), a0 now resolves its family and compiles before failing a later grip gate (exit 2, `DEGENERATE_HEIGHT`) instead of being wrongly called fingerless, and six 24-joint rigs are `HAND_SKELETON_INCOMPLETE` (exit 2). Hashes reproduced across fresh processes.

Caveat:

- Stage stays **CALIBRATING**. Multi-unit batch certification has **not** started; the breadth run is diagnostic. The left hand still has no certified compiled fixture and no accepted assemble, the surface calibration is unchanged, and no external provider callback invokes the ingestion chain automatically - the provider round trip remains `autorig` + `poll`/`download` with the ingestion step running on the downloaded file.

## 2026-08-27 - Slice A2.12: a compiler PASS is not a licence, and semantic landmarks belong to the skeleton family

Decision:

- **Height landmarks are semantic roles resolved by the injected family, not a global string list.** `HEIGHT_HEAD_CANDIDATES = ["head_end", "Head"]` lived in generic code, so raw-Mixamo spelling measured `0.0` and a0 was rejected as `DEGENERATE_HEIGHT` - a false geometric claim about a perfectly good humanoid. Adding `mixamorig_Head` to the list was explicitly rejected as the same defect one asset later. Landmarks are now roles (`head_top`, `foot_floor`) that `mixamo_52_hand_family.gd` resolves against the actual skeleton through the alias table it already owns; generic ingestion, height and assembler code contains no rig prefix at all, and an architecture test reads those three files as text to prove it. The measurement declares its canonical space (skeleton space, the space the fixture is compiled in), and raw Mixamo and the Godot retarget of the same humanoid measure `0.888740688562393` within `1e-9`.
- **`HUMANOID_HEIGHT_LANDMARKS_UNRESOLVED` and `DEGENERATE_HEIGHT` are different facts.** "I could not find the bones" is not "this humanoid is flat". `DEGENERATE_HEIGHT` may only be used once the landmarks are validly resolved, so a naming problem can never again be reported as a geometry problem.
- **Geometry identity and rig/deformation identity are separate levels.** `source_mesh_sha256` covered the vertex streams only, so a re-import that preserved the mesh but moved a bone rest or a skin bind pose kept the identity valid while every compiled bone-local marker moved. It is replaced - not reinterpreted - by `source_geometry_sha256` (surfaces, vertices, indices, normals, UVs) and `source_rig_sha256` (skin bone indices, skin weights, bind matrices, bone names/semantic mapping, parent hierarchy, every bone rest transform, mesh-to-skeleton relation). The names now describe what they bind. Bind pose, rest pose, hierarchy, weights and bone indices all invalidate; runtime pose, ancestor transform, scale, placement and a fresh process do not.
- **Acceptance is owned by the step that observed the chain, not by file placement.** A classified-REJECTED asset's staged artifact used to load, bind against its own mesh and be indistinguishable from an accepted fixture; only its directory kept it out of the game. Compiled evidence (`hand_fixture_evidence_v3`), rejected diagnostic and certified runtime fixture (`hand_fixture_certification_v1`) are now three distinct states with one direction, and `hand_fixture_certification.gd` - not the compiler - mints certificates. A staging file copied or renamed onto the published path is refused **by resource type**: it has no certification envelope at all, so no flag inside it can lie.
- **A lone `certified = true` is worthless, so the envelope binds what the acceptance was true FOR.** Fixture content hash with the evidence embedded verbatim, source geometry and rig identity, family id + version, compiler version/evidence schema/compiler-calibration id + version, policy id + version and policy-calibration id + version, acceptance schema + version, the completed chain, the certified sides, and a digest of the canonical acceptance report - all inside the certificate's own hash. All eight chain steps must be recorded or the certificate cannot load. Editing the verdict, swapping the report for another one that says `pass`, and an honestly re-hashed certificate whose report is not a pass are each refused, each with its own regression.
- **Publication is atomic and never destructive.** The certificate is written to staging, re-read from disk and verified, then `os.replace`d onto the destination via a temporary file beside it. A2.11 wrote straight into the destination, so a process death left a truncated resource where the game loads. An interrupted publish now leaves the previous accepted artifact intact, and a rejection never overwrites or deletes an accepted one because a rejected asset never reaches the publish step.
- **Family version is verified at load and at assembly, by the caller.** It sat inside the payload hash but nothing compared it to the family actually in use. The runtime caller now supplies the expected family id **and** version independently of the artifact; a foreign family is `FIXTURE_FAMILY_MISMATCH`, a foreign version `FIXTURE_FAMILY_VERSION_MISMATCH`, and an empty expectation - from the caller or from a family that declares no version - is a refusal rather than a skipped check. Compiler and calibration versions are not accepted as a substitute.
- **Verification is a declared contract, not a method that happens to exist.** The assembler probed `fixture.has_method("verify_against_mesh")` and treated absence as "unbound but fine", which is exactly how the hand-authored A2.7 oracle assembled with `verified: false`. Fixtures now declare `certified_runtime_v1` or `test_only_reference_v1`; anything else, or nothing, is `FIXTURE_BINDING_UNSUPPORTED`, a certified contract that cannot honour itself is `FIXTURE_VERIFICATION_REQUIRED`, and an `ok` result without `verified` fails closed before any pose or socket. The decisive regression is a fixture that implements the verification method *perfectly* and is still refused for lack of a declaration.
- **The authored oracle is test-only, behind two independent gates.** The caller must inject `reference_fixture_mode` **and** the environment must set `EOM_ALLOW_REFERENCE_FIXTURE=1`. A production composition never sets the first; a shipped runtime never sets the second, so reference mode self-fail-closes outside a test harness. Through the normal production assembler the oracle is `FIXTURE_NOT_CERTIFIED`, and the F6 preview keeps using the certified compiled fixture.

Rationale:

- All three defects had one shape: a check that could be satisfied without being performed. A landmark list that cannot see the asset's spelling, an identity that ignores the thing that actually deforms the mesh, and an acceptance that is a directory rather than a claim. Each was fixed at the root - ownership of the alias table, what the hash covers, and who may mint a certificate - rather than by adding a second, weaker check beside the first.
- The regressions were written to fail if the fixes were cosmetic. Sabotage rehashes tampered artifacts **correctly** so only the intended level can catch them; the acceptance report is swapped for a self-consistent one that says `pass`; the staging file is physically renamed onto the published path; and the raw-a0 full chain runs the real CLI ingestion in a separate process rather than an in-process approximation.
- a0 was not forced to ACCEPTED. It now passes import, family resolution, humanoid normalization, right-hand compilation, artifact integrity and rig binding, and is classified `THUMB_OPPOSITION_GATE_FAILED` at the grip gate. The remaining difference from a1 was traced to concrete rig data rather than the surface evidence: a0's compiled thumb surface passes and every magnitude invariant passes, but its thumb-chain rest orientations differ from the retargeted representation the A2.7 joint angles were authored against, so the rejection names the thumb *approach* invariants. The two representations also have different geometry identities despite the same mesh AABB.

Caveat:

- Stage stays **CALIBRATING**, and no external provider is connected: the round trip is still `autorig` + `poll`/`download` with the ingestion step running on a local file. No gate, threshold, pose, socket parameter or calibration id/version was changed - right-hand A2.7 parity, the A2.6 `tau = -90` rejection and the left `PAD_PATCH_AMBIGUOUS` fail-close are unchanged. Resolving a0's thumb approach direction is grip calibration and was deliberately left out of this slice, so the paid multi-unit batch is not yet justified: exactly one asset certifies.

**Superseded by A2.13a on two points.** The claim that the envelope proves the chain passed is wrong - it proved integrity after minting, while the chain and the verdict were supplied by the caller. And the a0 diagnosis in the Rationale above (rest orientations 90 degrees from the calibrated representation) was refuted by direct measurement. See the A2.13a entry.

## 2026-08-27 - Slice A2.13a: the certifier must run the chain it certifies

Decision:

- **No public certification path may accept a completed chain, a gate PASS or an acceptance verdict.** A2.12's `Certification.certify()` took `chain` and `acceptance_report` as parameters and checked neither against anything that ran, so `certify(evidence, {"chain": REQUIRED_CHAIN, "acceptance_report": {"pass": true}})` minted a certificate that verified, loaded through the production loader, assembled as `certified_bound`, reported `verified = true` and survived save/load - with zero gates run. The certifier recorded its caller's summary. That is an authority inversion, and it is removed: the acceptance chain now lives in `hand_fixture_certification_authority.gd`, which is the only public certification entry point and has no parameter for any claim about execution.
- **The certification owner runs the real chain against real dependencies.** Given only an asset path, a staging path, the hands, a policy id and a weapon, the authority resolves the family and the policy from its own registries and itself imports the asset, resolves the semantic height landmarks and measures the humanoid, compiles the evidence, writes and re-reads it from disk, derives geometry and rig identity from the file rather than from the payload, drives the real production `EquipmentAssembler` and reads the achieved contact patch out of the real grip engine. A "gate receipt" design where the caller constructs the evidence objects was rejected: receipts are as fabricable as a verdict unless their provenance is the gate owner itself.
- **The canonical acceptance report is an output, and the verdict is derived rather than declared.** Each chain step contributes one entry carrying its own measurement - the identities it observed, the height it measured, the achieved `closest_patch`, the invariant verdict - and minting refuses when a step is absent, carries no observation, reports both a pass and an error class, or observed a different rig, geometry, family or policy than the one being certified. `verify` re-derives `pass` from those entries at every read, requires the recorded chain to be exactly `REQUIRED_CHAIN` in order (no missing, extra, duplicated or reordered step), and requires the report's identities, family + version, policy + version and calibration to equal the envelope's. A report that names another asset or a policy that does not exist is therefore refused even when its digest is recomputed correctly: **the digest protects the report's integrity, it never establishes its truth.**
- **`bind_sanity` and `grip_ground_truth` are merged into one `assemble_and_measure` step.** They were never two independent gates. The full surface-truth gate runs inside `assemble()`, and the second step only re-read `closest_patch` out of the same result. Claiming two gates for one measurement is the same defect as claiming a chain that never ran, so the chain now says what happened. `ACCEPTANCE_SCHEMA` is `hand_fixture_acceptance_v2` and A2.12 certificates are refused rather than reinterpreted; the published `uthana_a2_hand_fixture.tres` was regenerated by the new authority.
- **The bind-sanity bootstrap fixture is marked by its type, not by a flag.** The chain needs a fixture before a certificate exists, because the assembler accepts nothing else. A2.12 minted an ordinary certificate claiming the whole chain with `provisional: true` - a field no consumer read, which made it fully privileged. It now carries a distinct `acceptance_schema`, so `verify` refuses it unless a caller explicitly opts in and `Certification.save()` refuses to write it at all.
- **Certificate verification and runtime verification are separate, documented, and both required.** Certificate verification proves the envelope has not drifted, that the certificate has the shape only the canonical path produces, that it is bound to specific evidence, rig, family and policy, and that its verdict follows from its own recorded observations. It does **not** prove the measurements were taken - no local check can, absent a signing authority - so it is not the safety property. Runtime verification re-derives geometry and rig identity from the live mesh and skeleton, re-checks family and policy, and re-runs bind sanity and the achieved-geometry gates on every use. A certificate is prior acceptance evidence, never permission to skip a gate.
- **The pose calibration and policy version an acceptance was measured under are bound.** A retuned calibration payload or another grip policy may not reuse a certificate: `FIXTURE_CALIBRATION_MISMATCH`, `FIXTURE_CALIBRATION_VERSION_MISMATCH`, `FIXTURE_POLICY_MISMATCH`, `FIXTURE_POLICY_VERSION_MISMATCH`.
- **A test helper that returns success when an earlier step refuses is a false green.** `_assemble_fails()` in `test_hand_fixture_compiler.gd` reported "the grip was refused" as soon as certification *or* loading refused, so five tests about the assembler could pass without the assembler being called - and after this slice certification legitimately refuses tampered evidence, which would have made all five vacuous. The probe now mints a real certificate for the real asset through the real authority, loads it through the real loader, and only then swaps the in-memory surface evidence, so the assembler is the only thing that can refuse it. Each negative asserts the stage reached, the exact error class and the exact reason.

Rationale:

- The A2.12 defect had the same shape as the three defects A2.12 itself fixed: a check that could be satisfied without being performed. The fix is the same in kind - move ownership to whoever can actually observe the fact - rather than adding a second, weaker check beside the first.
- The regressions go through real public boundaries only: the authority's own API, `verify`, `save` + `load_certified`, the runtime loader and the assembler. Sixteen forged reports are each re-digested and re-hashed honestly before being offered, and each is refused with a named class through all four paths. Zero-gate minting is refused per step: every one of the seven required steps is individually dropped and individually named in the refusal. An instrumented counter records how many times each real operation was invoked, asserted both in-process and across the subprocess boundary, so "the chain ran" is evidenced by call counts rather than by a name in an array. The A2.12 exploit keys are also passed verbatim into the new API on a side the compiler classifies, and are inert: the refusal is the real `PAD_PATCH_AMBIGUOUS` at the real step.
- **The A2.12 a0 diagnosis was wrong and is retracted.** A2.12 recorded that a0's thumb-chain rest orientations differ from the Godot-retargeted representation the A2.7 angles were authored against, and that this is why the approach invariants fail. Measurement refutes it: a0 and a1 reach the same anatomical joint pose to within ~1.5 degrees despite a 90-degree difference in the hand's rest basis and a 100x armature scale, because the pose is applied as rest-relative deltas about axes derived from the rig - the pipeline already normalises the representation difference. The real difference is the **compiled surface**: a0 resolves 7 pad triangles where a1 resolves 10, with materially different normals and winding, and the compiled pad normal is an input to the derived anatomical axes, so the surface difference rotates the frame the approach is measured in. a1 clears the axial gate by only ~1%, so the margin is thin on both sides. That is surface work and was deliberately left out of this trust-boundary slice.

Caveat:

- Stage stays **CALIBRATING** and the **paid provider batch remains closed**: no provider is connected, no credential is read, and exactly one asset certifies. No pose, surface derivation, anatomical axis, authored angle, threshold or grip gate was changed - a0 still reaches `assemble_and_measure` and is refused `THUMB_OPPOSITION_GATE_FAILED` on both approach invariants, exit `2`, no certificate, nothing published; a1 keeps full A2.7 parity. Certificate verification still cannot prove that a recorded measurement was really taken; that residual is documented rather than papered over, and the live runtime gates remain the safety property. Compiled thumb-surface invariance between the two deliveries is unresolved and is the next slice.

**Superseded on one point by A2.13b:** the a0 result recorded in the Caveat above is no longer current. The surface divergence was found and corrected, and the raw delivery now certifies through the unchanged gates. See the A2.13b entry.

## 2026-08-27 - Slice A2.13b: the compiled thumb surface belongs to the humanoid, not to the delivery

Decision:

- **Surface classification happens in one declared canonical space, and normals are carried correctly into it.** The A2.13a winding rule compared a triangle's **skeleton-space** face cross product against its imported shading normal carried by `pose · rest⁻¹`. That carry omits the skin bind pose and uses the basis where the **inverse-transpose** is required, so the two vectors being compared lived in different frames, and whether the mismatch flipped a triangle depended on the delivery's bind representation. Classification is now done in `thumb_distal_rest_local_v2`: positions are CPU-skinned vertices in skeleton space carried into the distal bone's own rest frame, and directions are carried by each vertex's own inverse-transposed blended skin basis with the reflection sign applied (`skinned_mesh_geometry.gd::skinned_normal_basis` / `skinned_normal_local`). This was diagnosed, not guessed: `tools/thumb_surface_correspondence.gd` maps every candidate of both deliveries into that common space with all lengths in digit lengths and reports the **first** operation at which a corresponding pair diverges. The candidate set (30), the tip component (20 triangles), the centroids and the stations all agreed; the winding decision did not, on **7 of 30** candidates.
- **Winding is one decision for the whole surface, taken by consensus of two independent authorities, and ambiguity fails closed.** The geometric outward direction and the transformed imported normals must agree by a margin; disagreement is `PATCH_WINDING_UNDERIVABLE` rather than a silent geometry-only decision. There is no per-triangle auto-flip and a negative determinant is handled explicitly. The imported shading normal is a cross-check and never the sole classification authority. The A2.6/A2.7 contract that achieved-pose ground truth uses real CPU-skinned triangles with renderer-equivalent bind matrices is unchanged.
- **A fixture may no longer legitimise its own surface.** The bind-time `|nail·pad − rest_nail_pad_dot|` check and its achieved-pose twin compared the fixture with itself, so a surface classified onto the wrong side of the digit passed them perfectly. They are true statements about **deformation drift** and are kept under names that say so (`thumb_surface_evidence_incoherent`, `thumb_surface_deformation_drift`, `thumb_surface_geom_deformation_drift`), and the anatomical question moves to `thumb_surface_anatomy.gd` - **one** implementation asked by the compiler on the patches it just selected and by the grip engine's patch bind on the patches a certified fixture claims. Every verdict comes from information the chosen patch's own normals do not produce: the resolved chain, this hand's chirality, the volar/radial frame, where each centroid sits off the digit's medial axis, the axial station measured from the distal joint in digit lengths, distal-segment weight dominance and patch non-overlap by triangle identity. New fail-close classes: `NAIL_PATCH_NOT_DORSAL_RADIAL`, `PAD_PATCH_NOT_VOLAR`, `NAIL_PAD_SAME_SIDE`, `NAIL_PAD_PATCH_OVERLAP`, `PATCH_NOT_DISTAL_STATION`, `PATCH_WEIGHT_BLEED_COMPONENT`, `PATCH_NORMAL_DISPERSED`, `THUMB_ANATOMY_*`, surfacing at bind as `GRIP_SURFACE_ANATOMY_REJECTED`.
- **Chirality is cross-checked, not trusted.** A hand frame's transverse axis is unsigned geometry; which end is radial is a fact about the hand. `hand_fixture_compiler.gd::frame_radial()` re-derives the sign from the frame's own thumb landmark and **compares** it against any declared `radial` - a disagreement is `HAND_FRAME_RADIAL_INCONSISTENT`, never a quiet repair, because a frame that contradicts its own landmark describes a different hand.
- **The pad normal keeps its role in the derived pose axes.** With the surface corrected the two deliveries agree on the pad normal to `dot ≈ 1.0` (previously 6.7° apart), so the `pad_rest_w → v_flesh → f_hat → MCP/IP flexion axis and CMC swing basis` coupling is stable and yields equivalent axes from both representations. Option 1 of the review was taken: the mesh-adaptive coupling stays and the independent anatomy module supplies the input validation it lacked. No new joint basis, no copied quaternions, no per-asset angle, no new calibration.
- **Compiler and evidence schemas are bumped to `hand_fixture_compiler_v4` / `hand_fixture_evidence_v4`,** so A2.13a evidence is refused rather than reinterpreted, and the published `uthana_a2_hand_fixture.tres` was regenerated by the authority.
- **A second F6 development preview exists** (`uthana_a2_dual_certified_grip_preview.tscn`): it runs **both** deliveries through the real certification authority, keeps the nodes that chain built so the club is attached by the generic assembler, and shows the certified status, fixture owner, nail/pad counts, approach axial/radial with their limits, closest patch and gate verdict. It loads no authored oracle, and a headless test asserts both that it cannot reach one and that both deliveries end up certified with the club attached.
- **The preview reports the producer's reading or reports nothing.** `closest patch` is read from the certification authority's record of the achieved-geometry step, which is the value the grip engine measured and the acceptance gate compared. It is never re-derived for display, and when that step was not reached the HUD names the absence rather than printing a patch. The regression drives the reader with doctored reports so it must echo even a refused reading and must go empty when the step is missing, and then checks the live chain **producer → report → HUD** with the expected value read from the grip engine rather than written into the test.
- **A development view may not hide the weapon.** Both preview framings declare that they show the club and are placed relative to the club the assembler actually built, so neither can put the torso between the camera and the grip. This removes a real ambiguity rather than a cosmetic one: an occluded club and a failed attachment look identical on screen, so a view mode that legitimately hid the weapon would make that distinction unobservable. The headless check asserts attachment, mesh visibility and in-frustum state for both views, plus that the overview camera is nearer the club than the body's own vertical axis.

Rationale:

- The A2.11/A2.12 restpose diagnosis was refuted in A2.13a but the *cause* was still unknown, and guessing it from final gate numbers had already produced one wrong answer. The correspondence tool was written first, for that reason, and reads the compiler's own candidate table rather than reimplementing classification so it cannot drift from what the compiler did.
- The invariance is asserted rather than assumed. `test_thumb_surface_invariance.gd` compiles the reference delivery and then requires the same surface - same plate counts, same facings within `1e-6`, same digit-normalised marker positions, same nail/pad relation, same anatomical verdict, byte-identical artifact - under a 3.7x ancestor, a 100x ancestor, a placed-and-rotated ancestor, and an active thumb pose applied before compilation. The raw delivery is compared the same way but with a looser facing tolerance, since it is a genuinely different file. A mirrored and a non-uniform ancestor must produce either the identical surface or a refusal from a named class, never a third outcome.
- The negatives target the failure modes the new code could hide. A mesh whose authored normals contradict its geometry is refused `PATCH_WINDING_UNDERIVABLE`; a frame with index and pinky swapped is refused `HAND_FRAME_RADIAL_INCONSISTENT`; swapped plates, one plate declared twice, a weight-bleed plate and a plate a whole segment too proximal are each refused by their own class; and a manipulated stored `nail_pad_dot` changes nothing, because the verdict never reads it. The superseded per-triangle winding rule is still recorded per candidate purely so the test can assert that it *would* have split this delivery - a test that the fix matters, not just that it passes.
- **The A2.8 hand-authored left reference fixture is refused by the new validation, and that is a finding.** Its nail plate sits at −0.917 along the dorsal-radial bisector this hand's own frame derives - the dorsal-*ulnar* flank - so it is not a thumbnail. The refusal happens at bind, earlier than the T2 contour gate that used to classify that side. It was self-consistent and anatomically wrong, which is exactly the class of surface this validation exists to catch.

Caveat:

- **The R4 axial margin is ~1% on both deliveries** (`approach_axial_fraction` 0.593724 and 0.593774 against a 0.60 limit; margin `0.0063`). Nothing was tuned to get there: τ, σ, the authored angles, the R4 limit and the approach thresholds are the A2.2/A2.7 values. Two deliveries of **one** humanoid agreeing to ~5·10⁻⁵ is evidence about representation invariance; it is not evidence that an arbitrary rig will clear a 1% margin, and it must not be read as batch readiness.
- The **left hand remains unsolved** and is now refused earlier than before; its compiler-side `PAD_PATCH_AMBIGUOUS` fail-close is unchanged.
- Stage stays **CALIBRATING** and the **paid provider batch remains closed**: no provider, service, credential or network call was involved in this slice.
- The **dual preview was visually accepted by the user on both deliveries**: the grips look practically identical, sit stably around the club and show no representation effect, float or gross penetration. That check found the two preview defects fixed above (`closest patch` read from a block the assembler result does not carry, and an overview camera on the wrong side of the torso). Neither touched the compiler, the surface derivation, the grip engine or any gate — the accepted close-up framing is unchanged.

## 2026-08-28 - Slice C2: spending money must require three independent mistakes, not one

Decision:

- **`--live` is no longer the whole barrier.** A live provider call now requires three *independent* kinds of evidence, checked in a fixed order by `tools/assetgen/live_gate.py`: the `--live` flag (per-command intent), `EOM_ALLOW_PAID_PROVIDER_CALLS=1` (per-machine permission), and `--confirm-plan <sha256>` (per-plan approval). They are deliberately different kinds: a flag cannot travel in an environment, an environment variable cannot travel in a command, and a digest cannot be guessed — it must be copied from a plan generated offline and read. No environment variable opens traffic alone, only the exact opt-in value counts (`0`, `false`, `yes`, `true`, `2` are refusals), there is no interactive prompt because CI would answer it `yes`, and there is no best-effort or provider fallback. Every cause has its own machine-readable code, so a regression cannot merge two.
- **Credentials are read only after all three barriers pass, and this is an ordering guarantee rather than a style choice.** Adapter construction previously called `load_credential()`, which meant every offline command — `dry-run`, `list`, `inspect` and now `provider-plan` — read a key before any barrier existed. Construction now reads nothing, presence is reported as `present`/`missing` without materialising a value, and the value is loaded lazily in exactly one place per adapter. `submit()` was reordered so authorization precedes the credential probe. The consequence that matters: a refused run has **nothing** to leak, and a refusal can never depend on whether a key happens to be configured. With the old order, an unauthorized run on a configured machine would report `PROVIDER_CREDENTIAL_MISSING` — which reads as "configure a key and it will run", the opposite of the intended message.
- **A creating call is never retried.** `UthanaProvider.submit` and `MeshyProvider.submit` both went through the shared `RetryPolicy(max_attempts=5)`, so a timeout or 5xx on a paid create could buy up to five characters for one approved job. Creates now use `transport.NO_RETRY`; poll and download keep retrying because they read an already-paid task and create nothing. Neither vendor publishes an idempotency key for task creation, so there is no safe retry to make — if one ever does, reusing the same key must be proven by a test before any retry is re-enabled. An ambiguous create is recorded as `submission_outcome: UNKNOWN`, not `FAILED`, because `FAILED` reads as safe to rerun and rerunning an ambiguous create is exactly how you pay twice. This inverted one existing test that asserted the create *did* retry and succeed.
- **One approved plan buys exactly one paid unit of work, enforced by the filesystem.** `JobStore.claim_submission` creates `artifacts/assetgen/submissions/<plan-sha256>.json` with `O_CREAT | O_EXCL`, which the OS guarantees succeeds for exactly one caller. That single primitive gives three properties: a rerun of an approved plan cannot pay twice, two concurrent runs cannot both submit, and — because the claim is written *before* the request leaves — a crash mid-submission leaves evidence that an attempt happened rather than a clean slate that invites a retry. The existing idempotency key still stops an identical *request* from being paid twice; the claim stops one *approval* from being spent twice even when the request differs.
- **The plan is the thing that gets approved, and the digest binds behaviour rather than the whole document.** `provider_plan.py` emits a canonical offline plan and hashes an explicit, self-documenting subset (`digest_covers`). Inside: provider, operation, operation parameters, the input's SHA-256, output destination, limits, timeouts, credential variable names, cost, the local steps that follow, and whether the preflight allows the upload. Outside: notes and the plan's own path, so regenerating an unchanged plan reproduces the same approval. `operation_parameters` is inside deliberately — `include_fingers=false` returns a rig the hand pipeline cannot grip with, and that must invalidate an approval instead of riding along on it. The digest is always recomputed from content, never read from the file and trusted, so editing a plan's recorded digest does not make it confirmable. `cost: unknown` is stated rather than omitted, because silence reads as free.
- **The test suite is isolated from the machine it runs on, mechanically.** `tools/assetgen/tests/conftest.py` clears every provider credential and the spend opt-in before each test, so a green suite cannot depend on locally configured keys or on an opt-in left over from a real run. `net_guard.py` arms a socket-level tripwire for the whole suite: any non-loopback `connect`, `create_connection` or `getaddrinfo` raises. That catches what transport injection cannot — a new adapter calling `urllib` directly, or a library doing its own fetch — which are precisely the mistakes that would otherwise be discovered by an invoice.
- **The offline double speaks the transport contract, not the adapter interface.** `tests/provider_double.py` answers `HttpRequest`s the way the documented Uthana endpoint does, so the *production* adapter runs unmodified on top of it: the multipart encoding, the GraphQL-200-with-`errors` quirk, the "no bundle asset yet means still rigging" polling rule and the authenticated bundle download are all exercised. Mocking `submit()` would have proven only that the orchestrator calls it. Every call is counted, so regressions assert `create_calls == 1` rather than trusting a status field that claims it.

Rationale:

- One flag being absent was the entire safety property, and absence is fragile: a flag gets copied out of a doc, pasted from shell history, or added by an agent that read the help text and wanted the command to work. A developer machine with `UTHANA_API_KEY` exported was one word away from spending. Three barriers do not make a mistake impossible; they make it require three unrelated mistakes.
- The regressions assert **real call counters** and **exact refusal codes**, not reported state. A manifest saying `CREATED` is a claim; `double.create_calls == 1` is evidence. An "it refused somehow" assertion would keep passing if the barrier ordering regressed and a credential were read before authorization — which is the specific bug this slice fixed. A sabotage check confirmed the suite is not vacuous: disabling the opt-in barrier and re-enabling create retries turned 10 tests red.
- The local chain from the double runs through the real orchestrator, the real download-and-hash, the real ingestion owner and the real atomic publish, with only the two external processes (provider, Godot) doubled. Godot's own side is covered by `slice a2`, so what this adds is the wiring: a downloaded provider artifact reaching ingestion, and only an ACCEPTED chain publishing. A compiler FAIL and a grip FAIL are each asserted not to publish — paying for an asset does not entitle it to reach the game.

Caveat:

- **Nothing is live-verified, and this slice does not claim otherwise.** No provider call has ever been made from this repository, no credential was read, no network access occurred and no paid job exists. The adapters remain written against published documentation and validated only against an offline double; the first real call is also the first test of whether that documentation is accurate.
- **No local mesh currently qualifies for the first live smoke.** The offline gate returns `NO_SAFE_UNRIGGED_CHARACTER_INPUT` across all ten local humanoids: every one is a Meshy delivery already skinned to a 24-joint fingerless rig and carrying animations. The best candidate on information value is `units/warrior/warrior_3d.glb` (30126 triangles against a0/a1's ~6400, 10.2 MB against a 30 MB ceiling, passing format, size, texturing, proportions and the A/T-pose band), blocked *only* by being a delivered bundle. Its precondition is a free local static, un-rigged, un-animated export that does not exist yet — deliberately **not** built here, since inventing a GLB rig-stripper was outside this slice. `bipedal_humanoid` and `hands_and_legs_separated` would additionally need explicit human waivers.
- The plan for that call exists and its digest is `57c6338999196d87a01ac9ff466f1be7973c7dc7dfbf81f89b1a897c6d52a6d0`, but it reports `executable: false` and confirming it today is refused with `PROVIDER_PLAN_NOT_EXECUTABLE`. It is a document, not an authorization, and the digest is bound to the mesh as it is today — meeting the precondition changes the input hash and invalidates it by design.
- Stage stays **CALIBRATING** and **no paid batch is open.** The first live smoke is a single Uthana auto-rig on one existing humanoid, chosen to isolate one question at minimum cost: whether the grip and R4 gates hold on a genuinely different hand morphology. The ~1% R4 axial margin recorded in A2.13b is unchanged and remains the reason that question is open.

## 2026-08-28 - Slice C2r: authorization belongs at the outbound boundary, not wherever it was convenient

Context: an independent forensic audit of C2 ([ASSET_PROVIDER_LIVE_SAFETY_REVIEW.md](reviews/ASSET_PROVIDER_LIVE_SAFETY_REVIEW.md)) found the three barriers correctly implemented **in the autorig CLI path** and absent or partial everywhere else. This slice repairs that. It is offline: no credential was read, no `.env` was loaded, no network access occurred, and the non-executable plan was not executed.

Decision:

- **Every CLI command declares exactly one risk class, centrally.** `tools/assetgen/command_risk.py` maps each subcommand to `OFFLINE`, `NETWORK_READ`, `REMOTE_MUTATION` or `PAID_CREATE`, and the central gate — not the command — decides what that class requires. A command with no declaration raises `UnclassifiedCommand` and fails a structural test, so the default for a new command is "does not build", never "unguarded". This is the root fix for the audit's first blocker: `auth-smoke` reached the network with the machine opt-in absent because it consulted its own `args.live` instead of asking anyone. Policy living in whichever function happens to need it will eventually live in one that does not.
- **Authorization is an object minted by the gate, not two booleans passed by a caller.** `JobOrchestrator(live=True, opt_in=True).submit(...)` was a complete paid create with no plan confirmation and no ledger claim, because barrier 3 lived one layer above in the CLI and any path that skipped that layer silently lost a third of the policy. A `ProviderCapability` (`capability.py`) is immutable, names exactly one operation class, provider, operation and endpoint, carries a module-private mint marker so a hand-built look-alike is refused, and — for paid work — binds the confirmed digest and the acquired claim and is single-use. It is demanded by adapters before a credential is read and by the production transport before it sends. **The transport is the lowest enforced boundary in repository-owned code**, which is the point: a check at the most convenient layer is a check the next call path can miss.
- **The threat model is stated honestly rather than overclaimed.** Python cannot stop code in this process from importing the mint token, monkeypatching the check, or reading `os.environ` and calling `urllib` itself; a hostile local process with repository access can always spend money because it can always read the same credential the legitimate path reads. What the design prevents is an *alternative, incomplete or newly written repository call path* reaching a provider with less policy than the documented one — which is what happened three times. No cryptographic or sandboxing claim is made.
- **All three paid commands share one executor.** `autorig`, `shield-multiview --submit` and `shield-3d --submit` go through `paid_executor.py`, which recomputes the plan from the files on disk, verifies it is executable, verifies the supplied digest, requires the current endpoint to match the approved one, acquires the claim, mints the capability, performs exactly one create and durably records the task id or `UNKNOWN`. There is no paid-create path that accepts less. Structural rather than diligent: a future paid command inherits the whole policy because it cannot submit without this function. `--confirm-plan` now exists on all three, and the shield plans bind their real operation parameters and output destinations.
- **The claim and `UNKNOWN` ledger are universal, and `UNKNOWN` is permanent.** The claim covered only the autorig CLI path; it now covers every paid create, including direct orchestrator use. A recorded `submission_outcome: UNKNOWN` for the same paid identity refuses with `PROVIDER_SUBMISSION_OUTCOME_UNKNOWN`, and `UNKNOWN`, an accepted task id and a completed claim are all non-replayable. **No override is implemented, deliberately** — recovery is a human procedure that has yet to be designed, and shipping an override in the same slice as the guard would defeat the guard. Claim files are `fsync`ed with a directory sync where supported and later transitions replace atomically; disk-full, permission and corrupt-ledger errors fail closed.
- **Endpoint identity is part of the approval.** The plan digest survived a change of `UTHANA_API_BASE`, so one approval covered an authenticated upload to a different host. The canonical endpoint — scheme, normalised host, port, base path, provider — is now inside the digest (schema `provider_plan_v2`), recomputed at submission and required to agree exactly. `https` is mandatory, an authenticated cross-origin redirect is refused rather than followed, and environment proxies are explicitly **disabled** rather than inherited. That last one mattered because a loopback proxy is exactly the destination the offline tripwire permits: `HTTPS_PROXY=http://127.0.0.1:8888` would have moved a credential off-machine without failing a single test.
- **A provider string never becomes a local path.** The audit turned Uthana's `f"{character_id}_rigged.glb"` into a real write inside `C:\Windows\Temp` by naming a character `C:/Windows/Temp/...`, because `pathlib` discards the left operand when the right is absolute. Sanitising was rejected as the fix — separators, alternate separators, drive letters, UNC paths, NTFS alternate data streams, reserved device names, percent-encoding and Unicode normalisation are a losing game across two operating systems. Names are built from data this repository owns (local run id, our neutral artifact kind, fixed extension), the provider's suggestion is kept as metadata, and `artifact_paths.py` is a second line that proves the resolved destination is beneath the artifact root and refuses symlink escapes.
- **Request diagnostics are safe by construction.** `HttpRequest` had a generated `repr` that printed the base64 Basic token verbatim, and the raw-substring scrubber could not see it because the wire form is `base64(key + ":")` rather than the key. Secret-bearing headers are now redacted **by header name semantics**, derived forms (base64 padded and unpadded, percent-encoded) are registered when a credential is loaded, and the minimum registered length is low enough that a short or mistyped key is still masked. Offline planning no longer reads a credential value at all: the plan's leak self-check used to look up every variable it merely *named*, which is precisely the eager read the rest of the design avoids.
- **The offline double judges the protocol instead of matching a substring.** It routed creates on `b"create_character" in body`, so a request with `operations` renamed to `ops` — which the real endpoint rejects outright — still looked like a successful create. `tests/multipart_oracle.py` parses the GraphQL multipart-request specification independently of the production encoder and verifies the exact field names, JSON validity, the file mapping and the mapped variable path. A double that shares its oracle with the code under test proves only that the code agrees with itself.

Rationale:

- Every one of the audit's blockers had the same shape, and it was not a shape you fix by being more careful: authorization was checked where it was easy to check rather than where traffic leaves. Three different commands lost three different barriers, none of them by anyone's intent. Moving the check to the egress boundary is the only version of this that a future command cannot get wrong by omission.
- The regressions are written the way the audit *measured* each defect — outbound counters, exact refusal codes, and credential non-access observed on `os.environ` itself rather than by patching `load_credential`, since an adapter reading the variable directly would sail past a patched loader. Twelve injected defects were each detected: removing the opt-in barrier turned 10 tests red, re-enabling create retries 4, removing the adapter capability check 5, removing the transport check 3, dropping the endpoint from the digest 1, making the claim non-exclusive 1, removing the `UNKNOWN` replay check 1, an adapter re-deriving its filename 9, removing path validation 13, a leaky `repr` 1, an eager environment read 2, and dropping derived secret forms 1.
- **No triangle-budget gate was added.** The audit established that the repository declares no polygon-budget contract, and inventing one inside a security repair would smuggle a product decision through a safety slice.

Caveat:

- **Exactly-once across an unreliable network is not achievable locally and is not claimed.** Neither provider offers an idempotency key or a lookup by client submission id, so a network failure after the provider accepted a create but before we received the task id cannot be distinguished locally from one that never arrived. The design guarantees at-most-once locally; the residual case is a permanent `UNKNOWN` that a human resolves in the provider's UI.
- **Still nothing live-verified.** No provider call has ever been made from this repository. The first paid smoke remains closed and requires new explicit human authorization.
- **Still no usable local candidate.** `warrior_3d.glb` is a potential *morphological calibration probe* only: already rigged and animated and therefore non-runnable as autorig input, approximately 30k triangles, and not evidence of production-representative batch readiness. The v1 digest `57c633…` named a plan under the old schema; the current plan digest is `d9d3bbe1…` and is likewise `executable: false`. Neither may be authorized. *(Superseded in part by C2s below: the rigged/animated blocker is now cleared by an offline bake, and the plan digest moved again.)*
- Stage stays **CALIBRATING** and no paid batch is open.

## 2026-08-29 - Slice C2s: the input the provider needs is produced offline, and the pose is the rig's own rest pose

Context: the pre-upload gate refused every local humanoid for the same reason — each is a delivered bundle that is already skinned to a 24-joint fingerless rig and carries animation clips. The gate was right, so the input had to change rather than the gate. This slice bakes `warrior_3d.glb` into a static, unrigged candidate offline. No credential was read, no `.env` was loaded, no network access occurred, no provider was contacted, and the plan this produces was not executed.

Decision:

- **The blocker is cleared by producing a different input, never by weakening a check.** `no_existing_rig`, `no_animation` and `not_a_fingerless_provider_rig` now pass because the file genuinely has no rig, no animation and no skeleton to misclassify. `bipedal_humanoid` and `hands_and_legs_separated` remain `UNVERIFIABLE` and were **not** auto-waived: the tooling cannot establish limb topology or finger separation from geometry, and a check that answers itself is not a check.
- **The bake is the rig's declared rest pose, evaluated by the engine that renders it.** Frame zero of a clip is a pose an animator chose and is not the rig's neutral; sampling it would ship an animated frame to an auto-rigger. Godot headless suspends animation, pins every skeleton to its rest pose, and evaluates each visible surface with the renderer's own bind matrices and weights. **No Blender**, as neither a production nor a development dependency, and no decimation or redesign: the candidate is the same surface, so it stays comparable to the source.
- **The operation is generic; the asset is an argument.** `static_export.py` plus `rest_pose_static_bake.gd` contain no hard-coded coordinates, node names or asset-specific special cases, and helper/rig/aux exclusion is **structural** — anything the renderer would not draw as character geometry — rather than by node name, because a name-based rule silently fails on the next export.
- **Serialisation is owned in Python, not delegated to the engine's exporter.** `glb_writer.py` copies the source's material and texture bytes verbatim, so nothing is re-encoded, and the byte layout is repository-controlled, which is what makes byte-level determinism a meaningful claim.
- **The output space is declared and proven caller-independent.** Handedness unchanged, `+Y` up, no yaw introduced, ground relation preserved, no height or unit normalisation, node transforms baked exactly once, and no transform left on the output node. Bakes from a translated, rotated, uniformly and non-uniformly scaled ancestor, and with an animation playing, each in its own fresh Godot process, produce **byte-identical** files (seven processes, one digest, maximum positional deviation `0.0`).
- **Equivalence is judged against an independent evaluation, not against the bake.** A comparison between the engine's result and the file written from it proves serialisation and nothing else. The validator re-skins the source in Python at the specification level — joint world transforms composed with inverse bind matrices, blended by the source's own weights — and compares that. Tolerances are derived from the float32 representation (2⁻²³ per accumulated term), not fitted to observed error, and serialisation must be **exact**.
- **The comparisons are order-independent because the importer rebuilds vertex order.** A positional diff by index compares unrelated vertices and reports the model's diameter. Hausdorff distance between vertex sets, sorted per-triangle areas, exact UV multiset equality, signed volume for handedness and stored normals against their own winding all survive a reordering while still moving for a real defect.
- **What an approval binds now includes what the input is.** `input_classification` is inside the plan digest (`possible morphological calibration probe`, not certified, not batch evidence), read from the candidate's own provenance and matched **by digest rather than by filename**, so a stale record beside rewritten bytes classifies as unknown instead of lending its description to a different file. Authorising a calibration probe must not also authorise a production run.
- **The candidate lives outside the game project.** `artifacts/assetgen/provider_candidates/` is git-ignored; a generated probe among committed runtime assets is something a scene can pick up by accident. The preview therefore parses the GLB at runtime instead of importing it, which also means what is shown on screen is the file rather than an editor-side reimport of it.
- **The last step before spending money is human, and the tooling says so.** `provider_candidate_static_preview.tscn` (development-only, F6) shows the original at rest beside the export under one camera and one light, banners the candidate as `MORPHOLOGY CALIBRATION ONLY`, and asserts **no** visual equivalence of its own.

Rationale:

- Three defects found during this slice all had the same shape — a wrong result that looked right — and each is now guarded by a test that fails for that specific reason. Godot's front faces are wound the **opposite** way from glTF's, so writing the engine's index buffer unchanged produced a file that re-imported into Godot looking perfect while every other consumer, including the provider, would see an inside-out model; the conversion now happens at one documented boundary and a signed-volume check guards it. `os.open` without `O_BINARY` on Windows inflated the output by one byte per `\n`, corrupting a 9.6 MB binary silently. And Godot's resource scanner skips dot-directories, so the re-import verification staged into `.tmp` could never be imported and the check degraded into "could not inspect" — a validator reporting that it could not run must not be readable as a pass.
- The test suite's centre of gravity is a sabotage matrix rather than a happy path, for the same reason: an animation-frame bake, a doubled transform, a rescale, a yaw, a reflection, inverted normals, a lost material or texture, a dropped surface, included helper geometry, smuggled skin data and a single float step between the arrays and the file must each be refused, and each is.

Caveat:

- **No live call is authorized.** The plan is `executable: false` while the two human confirmations are unresolved, its digest is `17f4d181c2e9b9dd92a17ad73cf03d0f95157d1a029161eb84f825b859559087`, and it was never confirmed, claimed or submitted. The earlier digests `d9d3bbe1…` and `57c633…` name plans for a different input or an older schema and remain non-authorizable. *(Superseded by the follow-up below: the confirmations were recorded, the plan is now executable, and `17f4d181…` joins the non-authorizable list.)*
- **Visual equivalence is pending.** Everything proven here is numerical. Whether the export looks like the same character, in a pose an auto-rigger can use, with separated fingers, is unanswered until the F6 review happens. *(Answered 2026-08-29; see below.)*
- **The engine-versus-specification agreement is established by the real run, not by the test suite.** The bake double evaluates the rest pose with the same specification-level code the validator compares against, so the automated tests prove the plumbing and the refusals; the agreement itself comes from running the real engine on the real asset and is recorded in the candidate's provenance.
- **~30k triangles, and no polygon-budget claim.** The export is geometry-preserving, so the candidate carries the source's triangle count against the certified a0/a1 mesh's ~6.4k. The repository still declares no polygon-budget contract, no triangle gate was added, and decimation was deliberately not performed: a decimated surface is a different surface whose hand anatomy would need its own validation. The candidate is hand-morphology and R4 evidence, not production-batch evidence.
- Stage stays **CALIBRATING** and no paid batch is open.

## 2026-08-29 - Slice C2s follow-up: a human answer becomes data, and the smoke plan becomes executable without becoming authorized

Context: the F6 review was done and the answer was PASS on all three questions — but there was nowhere to put it. The gate had always *declared* that an `UNVERIFIABLE` check needed an explicit human waiver, while no mechanism existed to give one, so no plan could ever have become executable and the declaration was decorative. This follow-up builds the mechanism, records the three observations, regenerates the plan, and removes the generated candidate and its provenance from Git tracking, where a restart had accidentally committed them. Still no credential read, no `.env`, no network access, no provider contact, no plan confirmation, no claim and no submission.

Decision:

- **A human verdict is recorded as data, in a committed ledger, not as a flag or a code change.** `tools/assetgen/human_confirmations.py` writes `tools/assetgen/human_confirmations/humanoid_gate.json`. It is committed on purpose: a paid call is authorised partly by these records, so they belong in history where they can be read, attributed and disputed. The candidate they describe stays git-ignored — the decision is repository history, the generated artifact is not.
- **A confirmation is bound to the exact bytes it was given for.** Re-export the candidate and every confirmation stops applying, because nobody has looked at the new bytes yet. Matching is by digest, never by filename, and an entry that cannot be applied is reported in `ignored_confirmations` with its reason instead of vanishing — a confirmation that silently does nothing is worse than one that is refused, because the operator believes the question was settled.
- **A person may resolve an unverifiable check and may never overturn a measurement.** Recording against a measured check is refused (`HUMAN_CONFIRMATION_CHECK_NOT_WAIVABLE`), and because the ledger is a text file, a hand-written override is *also* ignored at evaluation time and reported. An animated, already-skinned bundle does not stop being one because somebody says so.
- **A resolved check reads `WAIVED`, never `PASS`.** The distinction is the entire point: one verdict was measured here, the other was observed by a person elsewhere. The check keeps the observer, the date, the method and the statement, so no report can present an observation as something this tooling established. `PASS` remains reserved for what was measured.
- **Only a `PASS` may be recorded.** A human rejection is not a waiver; it is a reason to stop, and it belongs in a report and in this log rather than in a file the gate consults to decide that an upload is allowed.
- **A third question was added rather than assumed.** `visual_equivalence` asks whether a candidate baked from another asset still reads as the same character. It is asked only of a candidate whose provenance describes the exact bytes on disk, and is **absent** for a non-derived asset rather than passed: a check that did not apply and a check that succeeded are different states, and conflating them is how a gate quietly stops gating.
- **The approval binds the review and the provenance document.** `human_confirmations` and `input.provenance_sha256` are inside the plan digest. A second review of the same check produces a different digest, so one review cannot authorise the consequences of another, and editing the account of where the bytes came from invalidates the approval that rested on it. The ledger is read from the repository rather than passed in as an argument, so the plan an operator reads and the submission checked against it consult one record.
- **Accidentally committed generated artifacts are untracked forward, not rewritten out.** `651986b` was already pushed; amending or rebasing it would rewrite shared history to hide a mistake. `git rm --cached` on the two exact paths removes the tracked copies in an ordinary follow-up commit and leaves the local files in place for inspection.

Rationale:

- The mechanism is tested almost entirely through its refusals (`test_human_confirmations.py`), because that is where its value is: a stale confirmation, a transferred confirmation, an override of a measurement from either direction, an anonymous or unexplained entry, a non-`PASS` entry, and a corrupted ledger. A corrupted or unknown-schema ledger raises instead of reading as empty — silently empty would look like "no confirmations", which reads as a refusal and would hide the corruption behind a plausible outcome.

Caveat:

- **`executable: true` is not authorization, and nothing was authorized.** It means the plan's own preflight no longer refuses the input, so barrier 3 would accept the digest `30c6070f966da742ca04c0a590f67c3d2a9ce3e953404fb56532f4b52f98cede` instead of answering `PROVIDER_PLAN_NOT_EXECUTABLE`. Barriers 1 and 2 are untouched, the plan was not confirmed, no claim was acquired, no capability was minted and no credential value was read. `17f4d181…` (this candidate before the confirmations existed), `d9d3bbe1…` and `57c633…` remain non-authorizable.
- **The confirmations are trusted, not verified.** The tooling records who observed what, on which bytes, by which method; it cannot check the observation. That is why the observer, date, method and statement are in the record and in the digest.
- **The classification is unchanged.** Still a `possible morphological calibration probe`: not certified, not production-representative batch evidence, ~30k triangles, outside any declared polygon contract, and useful only for the first different-morphology grip and R4 calibration smoke.
- Stage stays **CALIBRATING** and no paid batch is open.

## 2026-10-23 - Agent governance: Claude Code replaces Cursor as the execution environment

Context: agent work moved from Cursor to Claude Code because running several parallel projects in Cursor became too expensive. The workflow lived in `.cursor/rules/empire-of-minds.mdc` (always-applied rule), `.cursor/skills/empire-of-minds-constrained-implementer/SKILL.md` and `.cursor/skills/empire-of-minds-player-guide-writer/SKILL.md`, and the constrained-implementer skill had also accumulated copies of N-slice boundary detail that `docs/` already owns.

Decision:

- **One authority per concern.** Root `CLAUDE.md` is the short always-loaded routing layer; `.claude/skills/empire-of-minds-constrained-implementer/SKILL.md` owns the reusable workflow (invoked as `/empire-of-minds-constrained-implementer`); `.claude/skills/empire-of-minds-player-guide-writer/SKILL.md` owns player-facing writing; canonical knowledge stays in `docs/`. The layering is recorded in [IMPLEMENTATION_GUIDE.md](IMPLEMENTATION_GUIDE.md) (**Agent Execution Environment**).
- **The Cursor files are removed, not kept as pointers.** No current requirement supports Cursor, and a second copy would drift. Every still-valid safeguard was carried into the new skill; the terrain/map/N-slice boundary paragraphs were not copied, because `CURRENT_ARCHITECTURE.md`, `MAP_MODEL.md`, `TERRAIN_SURFACE_TARGET.md`, `UNITS.md` and `PHASE_PLAN.md` own them and the skill now routes there. The Phase 1 guardrails are retired as obsolete; their lasting parts (no unrequested cloud/LLM/networking/provider dependencies) remain as general rules.
- **The workflow names modes explicitly:** planning/audit, implementation, verification, documentation-only, and review of an existing report or diff, where a report is a claim until the diff and verification are checked.
- **Delivery is tool-neutral.** Local (no staging, commit, push or PR) stays the default. The former `Delivery mode: isolated Cursor Cloud task` becomes `Delivery mode: isolated branch` with the same rules: baseline from `origin/main`, named branch only, draft PR, never merge or write to `main`.
- **Model selection is made in the session, not in task prompts,** unless a task explicitly requires a model.

Caveat:

- No hooks, permission rules or `.claude/settings.json` were added; every safeguard is expressible in `CLAUDE.md` and the skill.
- The external process document *Empire of Minds — Prompt-, skill- och styrdokumentsflöde* is not tracked in this repository and must be updated by hand to match.
- Earlier entries that mention the Cursor rule or skill, and the Phase 0 deliverable list in [PHASE_PLAN.md](PHASE_PLAN.md), are historical records and were left as written.


## 2026-10-24 - Basic Warrior MVP: a five-figure visual trial, separate from strict hand-fixture certification

Context: the owner moved priority from detailed hand-grip certification (C2t.x) to a visually usable MVP: five generated Basic Warrior figures standing in a row on the real map and swinging their clubs in sync, to judge varied starting warriors at game scale.

Decision:

- **The trial is an MVP, not certification.** It uses the existing image → static mesh → Uthana rig chain, the existing animation library and the existing club asset. The club is attached with the existing non-certified palm-socket path (`presentation/world/generated_warrior_equipment.gd`), labelled as an MVP fallback. The strict hand-fixture certification track stays a future track and is not a condition for the trial; no certificate is minted or faked and no validity check (invalid resources, NaN, missing required bones) is switched off.
- **Basic Warrior is a generative archetype, not five classes.** The owner's template is introduced as [ASSET_REQUEST_PACKS/BASIC_WARRIOR_V1.md](ASSET_REQUEST_PACKS/BASIC_WARRIOR_V1.md) with five profiles as test points in the variation space. Definitions are locked before any image is generated; stats are the existing warrior stats, never derived from an image. No power-band mechanism exists yet, so gameplay variation is recorded as an open gap.
- **Paid generation needs its own budget approval.** The C2t.5 budget does not carry over; no subscription, top-up or paid retry without separate approval.

Caveat:

- Image-to-3D normalises absolute size and provider rigs arrive in different units, so the demo normalises every figure to the A1 reference height; intended height variation does not survive to the game in this trial.
- The demo is a development view (`game/dev/basic_warrior_demo/`); its in-phase loop is a viewing mode, not gameplay.

## 2026-10-25 - Basic Warrior MVP accepted; integrated into the game path behind a dev override

Context: the owner accepted the Basic Warrior demo as the MVP (small finger gaps and some foot sliding included) and asked for its working behaviour in the game's real unit, movement and combat flow, with one implementation shared by demo and game.

Decision:

- **MVP grip, not the palm socket.** The club is held by the labelled MVP grip (`presentation/world/basic_warrior_mvp_club_grip.gd`, owner mandate 2026-10-25), which supersedes the palm-socket fallback named in the 2026-10-24 entry. It is never a certificate; the strict ingest refusals of all four rigs stay recorded.
- **One setup module.** `presentation/world/basic_warrior_visual.gd` sets up a Basic Warrior figure (rig, package clip library, hip-height normalisation, sole plane, MVP club, grounder settings) for both the demo and `WorldUnitsView`.
- **Dev override only.** `EOM_BASIC_WARRIOR_MODELS=1` (or slot letters) renders the humanoid melee types `warrior` and `generated_warrior` with figures A, B, C and E, cycled by unit id. Presentation only: no stats, no snapshot or server change, no UI; other types are unchanged and the override is off by default.
- **Grounder opt-ins stay opt-in.** Stance steps and `hold_state_on_direct_pass` (the view's per-tick combat passes no longer finish steps or blends in one frame) are enabled only for these figures; every existing rig keeps its behaviour.

Caveat:

- The figures have no Spine02/Spine01, so the view's slope attack pitch is not applied to them; the strike aim stays the authored swing.
- D stays failed (humanoid gate, before rigging); no retry.

## 2026-12-29 - Basic Warrior MVP merged; one generated warrior per scenario, template v2

Context: the owner accepted the Smart Topology figures and the walk tempo in the game and asked for the MVP in main, plus a reusable prompt template that reads as a rougher early warrior.

Decision:

- **One variant per scenario.** A scenario's warriors share one generated figure, and a saved figure is reused without new provider calls. A-E remain a development test, never variation within a match. This supersedes the figure set of the 2026-10-25 entry: the v2 package has all five, D included.
- **Meshy Smart Topology is the body path** for this chain (`meshy-t2.5`, target 6,000 triangles, explicit version), then Uthana with fingers. A result far from the target is refused, not decimated.
- **Template v2 is the current prompt template**, used by the builder itself (`tools/basic_warrior/`). Version 1 and everything locked with it stay unchanged.
- **Appearance follows the decided unit definition.** A warrior definition names a unit type and may not carry stats.

Caveat:

- The grip is an MVP and not certified. Template v2 has not been generated from; its look is unproven.
- No scenario data selects a figure yet, and appearance has no link to protection, civilisation or player colour data.
- Known failure, limit not raised: `test_basic_warrior_game_path.gd` reports figure C's foot reach at 0.91-0.92 of the leg while walking (limit 0.90), a consequence of the accepted walk cadence. The other 182 of 184 checks pass.
- In the v1 provenance file the hash of the shared animation library predates its rebuild on 2026-10-25; the record was left as written.

## 2026-12-29 - The tech tree's shown connections are the decided dependencies

Decision (project owner):

- The connections shown in the tech tree are deliberate, decided dependencies, not a layout sketch. The older prerequisite set in `ProgressDefinitions` does not override them; this supersedes the 2026-05-10 entry on that point only. Research data is adapted in a later task.
- The current card content is the MVP starting point, not a full specification. Extra unlocks and bonuses from older images are idea material.
- Basic Warrior stays producible from the start without research.
- Order of work: clarify the design, connect one small progression, then visual contracts and generation one unit type at a time. See PHASE_PLAN.md, "Planned - Ancient tech tree".

## 2026-12-29 - Bronze-Armed Warrior: two-handed reference later, one-handed shortcut for the MVP

Decision (project owner):

- Long term, Bronze-Armed Warrior is the reference implementation for generated units with two-handed melee weapons: a reusable contract plus unit- and weapon-specific parameters (EQUIPMENT_INTERACTION.md, "Two-handed melee").
- For the MVP it may use the existing one-handed grip with compatible equipment and animation. This is a temporary presentation solution; dependencies, stats and production requirements are unchanged, and the older 3D model is not verified with it.
- Priority: playable loop first, general two-handed pipeline later.

## 2026-12-30 - Research joins the 3D match: Controlled Fire -> Hearth

Decision (project owner), provisional MVP values:

- Capital gives 1 research per own turn; no active choice means no research and nothing saved; only Controlled Fire (6) can be researched; Hearth costs 2 production, gives +1 production per turn, once per city.
- Warrior and Settler stay free from the start. This replaces the N8b rule that the world path has no unlock gating and no `progress_state`.
- Details and timing: PROGRESSION_MODEL.md, "Research in the 3D match".

Implementation consequence: `progress_state.py` and `progress_unlock_resolver.py` are shared, map-neutral modules, so the world modules may import them. Matches saved before this change are read with defaults instead of migrated.

## 2026-12-30 - Generated content: lazy with look-ahead, kept in reusable world packages

Clarification of the intended direction (project owner). Runtime generation and the package format are not built; this entry orders no work and permits no paid calls.

- **Two parallel tracks.** One persistent standard world is built now, step by step, with development tools outside the game's runtime. It stays playable throughout, is used for playtests and becomes the first standard world shipped. Generation inside the game comes later, for new worlds; the standard world does not wait for it. Both use the same package, storage, provenance and reuse principles.
- **The current Basic Warrior is a temporary test figure**, not approved final art direction. A rougher warrior replaces it later.
- **Automatic runtime generation without human review of each job is the decided long-term goal.** A backend asset service owns orchestration, provider keys, job queue, validation, cache and distribution. People review during development and when generation profiles are qualified. Today's manual safety and cost barriers stay until a replacing policy is approved and implemented.
- **A missing visual asset never removes or changes gameplay.** It gets a labelled, compatible fallback, and no paid generation starts silently.
- In generated worlds, content is generated in the background as players approach the unlocks that need it, not all before the match. Only what is needed immediately must be ready at the start. Delay or failure never changes rules or blocks the match.
- A player can save a generated world (tech content, unit definitions, assets) and start new matches from it. This is separate from resuming a saved match.
- Actual outputs and versioned manifests are saved, so accepted assets and running jobs are reused instead of bought again. Selected packages can be offered as standard worlds.
- One variant per unit type in a scenario, shared by all clients.
- Open: how assets not yet generated in a partly finished package are completed, look-ahead thresholds and scheduling, validation criteria, deployment of the service, and who approves and pays within which budget limits.

Details: PHASE_PLAN.md, "Planned - Ancient tech tree", section 4; ASSET_PROVIDER_PIPELINE.md section 7.

## 2026-12-30 - Bronze-Armed Warrior in the 3D match

Decision (project owner), provisional MVP values:

- Stone Tools (6), Basic Mining (10) and Bronze Alloying (18) can be researched in that order; Bronze Alloying unlocks Bronze-Armed Warrior. Armory is not a requirement.
- It costs **4** production. The older unit data says 75 against Warrior's 40, on a scale the 3D match does not use; 4 keeps roughly that proportion to Warrior's 2.
- It uses the existing model, club, animations and one-handed MVP grip.
- Research and production numbers get one coherent balance pass later (PHASE_PLAN.md, Phase 7).

## 2026-12-30 - The whole tech tree is researchable; Exoplanet Expedition wins the match

Decision (project owner):

- All 21 techs can be researched along the decided connections. **All** prerequisites are required. A tech without implemented effects only opens the techs after it.
- The first player to complete Exoplanet Expedition wins. It is the deliberate end of a shortened Ancient era for playtesting; no further era, expedition production or military victory.
- Provisional costs: Fishing Methods 18, Exoplanet Expedition 30. All other values are unchanged.

Implementation consequence: `ProgressDefinitions` now follows the decided connections on both sides, also in the old 2D loop. The match result lives only in the snapshot (`match_result`); the status `finished` is derived from it. Rules: PROGRESSION_MODEL.md, "Research in the 3D match".

## 2026-12-30 - City territory: two separate conditions

Decision (project owner):

- A city may own a tile when it lies within the radius as the crow flies **and** is joined to the centre through the city's own tiles over continuous edges. The joining path may be longer than the radius.
- Radius 1 at founding; 3 is the limit for later expansion. No expansion mechanic now.
- No tile has two owners. Founding on owned land is rejected; there is no other minimum distance.
- Territory is server-owned and stored in the match. Older matches get it derived, never reset.

Details: CITIES.md, "Territory in the 3D match".

## 2026-12-30 - Mining from the foot of a cliff (direction only)

Decision (project owner), nothing implemented:

- A tile on the lower side of a cliff edge can have a particular mining advantage, by digging horizontally into the mountainside. It is directed towards the higher neighbour, concerns access and extraction only, guarantees no deposit, and does not change passability or territory. Bonus, tech, ownership and several cliff edges are open.
- Deposits exist from the start; technology and prospecting decide what a player can discover and extract.

Details: MAP_MODEL.md, "Mining from the foot of a cliff".

## 2026-12-30 - First city economy in the 3D match

Decision (project owner), provisional values for playtesting:

- Worked open ground gives 2 food, worked forest 1 food and 1 production, the centre 1 and 1 for free. Each inhabitant eats 1. Growth uses the 2D formula.
- No population limit: people without a tile give nothing and still eat. A shortage empties the store, and nobody is lost.
- The player locks inhabitants to tiles; the server places the rest, open ground first.
- Production costs: Warrior, Settler and Hearth 6, Bronze-Armed Warrior 12. The project registry is shared, so the old 2D loop gets the same costs.
- Forest is a tile property on the existing map. No parallel map and no compatibility path: matches created before this cannot be opened. Their files are not deleted.
- Forest is shown with simple firs until real assets exist. (Replaced 2026-12-31 by the owner's spruce model; presentation only.)

Implementation consequence: `city_economy_rules` owns growth, tile ranking and yields; the old 2D server adapters use the same growth step and ranking. Rules: CITIES.md, "City economy in the 3D match".

## 2026-12-30 - Pottery Workshop and Storage Hall in the 3D match

Decision (project owner), provisional values:

- Pottery Craft opens Pottery Workshop and Seasonal Calendars opens Storage Hall. Each costs 6 production, gives +1 food and is built once per city. Both may stand together (+2), and neither requires the other.
- The server's older `kiln` unlock is replaced by `pottery_workshop`, as in the client. Research costs and connections are unchanged.
- The project definitions are shared, so the old 2D loop also gets cost 6 instead of 2 for these two.

Rules: PROGRESSION_MODEL.md, "Research in the 3D match".

## 2026-12-31 - Archive Hut in the 3D match

Decision (project owner), provisional values:

- Glyphic Records opens Archive Hut: 12 production, +2 research per own turn, once per city, in all the player's current and later cities. Finished archives add to the palace's 1.
- The server's older `record_house` unlock is replaced by `archive_hut`, as in the client. Research costs, connections, overflow, switching and victory are unchanged.
- The project definitions are shared, so the old 2D loop also gets cost 12 instead of 2.
- No brake on expansion now; see the later balance pass in PHASE_PLAN.md, Phase 7.

Rules: PROGRESSION_MODEL.md, "Research in the 3D match".

## 2026-12-31 - Movement points in the 3D match

Decision (project owner): units have a movement budget per own turn, from the existing definitions (2 for Warrior, Settler and Bronze-Armed Warrior). A legal step costs 1. An attack needs at least 1 and uses up the rest. Founding needs none, and new units start full. This replaces the budget-free movement of N7; cliffs, occupancy and the other combat rules are unchanged.

Rules: MOVEMENT_RULES.md.

## 2026-12-31 - Wounded units are weaker

Decision (project owner): a living combatant loses 1 strength for every whole tenth of its max HP lost (0-9), never below 1. Both strengths in an exchange are fixed from the HP before the attack. The damage formula is unchanged, and units that cannot fight stay so.

Ranged combat will use the same deduction. A garrison's bonus to a city will not: it scales with the unit's share of HP instead (decided, not built).

Rules: ACTIONS.md, "Wounded units".

## 2026-12-31 - Two units per tile, escort and capture of settlers

Decision (project owner): a tile holds one military and one civilian or support unit of the same player. The two can be linked as an escort, which is never automatic; a linked pair moves, pays and advances together. Enemy settlers can be captured, unguarded or by the attack that defeats their guard. The captured settler cannot move or found until its new owner's next turn.

When the attacker already escorts a unit, that pair takes the tile and the captured settler goes to the attacker's former tile, so no tile ever holds two civilians. Capture never affects a city on the tile. Which model a player sees on a shared tile is a local choice and not part of the match.

Rules: MOVEMENT_RULES.md, "Two units on a tile"; ACTIONS.md, "Escort and capture".

## 2026-12-31 - City combat, capture and elimination

Decision (project owner): cities have 150 HP and base defence 20 plus the garrison's bonus. Every attack on the tile hits the city, and an enemy city is entered only by capture. The attack that brings it to 0 HP captures it, with everything that follows, as one change.

A city heals 10 at every start of its owner's turn, also under attack, so that small repeated attacks cannot stop its recovery. This replaced a proposal where attacks blocked it. Its units heal only in a round without attack. A captured city yields nothing at the end of that turn; when it was captured is stored on its own, not read from the healing mark.

Every player with a city has exactly one Palace, moved to the lowest city id when it is lost. A player is in the match while having a city, a settler or a unit that can capture cities. The last one left wins, beside Exoplanet Expedition. No time limit for a player without cities. A button to give up is approved as a separate step.

Rules: CITIES.md, "City combat in the 3D match".

## 2027-01-01 - High ground in melee, and the rules for ranged combat

Decision (project owner): an attacker on a higher tile gets a fixed +5 attack strength, against units and cities. It never counts in the attacker's defence against the blow in return, and the defender never gets it. Cliffs still block melee. Built as a first step, for the 3D match only.

Seven rules for Slinger and Archer are approved but not implemented: cost, shooting only, -10 against cities, a lone Settler as a target, no shots at a city with 0 HP, a symmetric line of sight, and shooting while escorting. All values are provisional.

Rules: ACTIONS.md, "High ground" and "Ranged combat: decided, NOT implemented".

## 2027-01-01 - Landscape around the 3D map

Decision (project owner): the 3D match shows the map as a region in a mountain valley, not as a floating board. A ravine outside the tiles marks the end of the playable land. Drawn edges and cliffs may leave the hex line by at most 8 % of the hex width; rules, collision and tile data stay exact hexes.

It is on by default and generated from the map alone, so every map gets one without work by hand. To make that hold, the terrain builder no longer fails on a cliff through x = 0, where the sign of zero made one place into two.

Rules: MAP_MODEL.md, "Landscape around the map in the 3D match".

## 2027-01-01 - Forest costs 2 movement points

Decision (project owner): a step into forest costs 2 movement points by default, open ground still 1. With today's budget of 2 a unit enters forest only with its whole turn's movement. An attack into forest still needs 1 point, and a city's own tile costs 1. The value is provisional.

Rules: MOVEMENT_RULES.md.

## 2027-01-01 - Sight, memory and real mist in the 3D match

Decision (project owner), seven points:

1. One sight rule, for exploring and for shooting: the straight line already decided, and land on a cliff above the viewer is not seen from below.
2. One can attack and shoot only what one sees, by any own unit or city. This changes the earlier rule that sight is the same in both directions.
3. Land seen earlier is slightly dimmed, without mist.
4. Forest does not block sight.
5. When a match is over both players see all of the map.
6. A match in progress goes on; its memory starts with what the players see then.
7. Everything changeable is known as last seen, except in a player's own land, which is always up to date. It applies to all that can change, also things added later. Units are not remembered.

The server decides and stores it, because today it sends the whole match to everyone. Built in three steps: sight and memory, hiding, mist as standard.

Rules: MOVEMENT_RULES.md, "Sight and memory".

## 2027-01-01 - Glimpses at the edge of the mist

Decision (project owner): in the tiles at the edge of the mist everything is drawn as it is, so that half mist always means the same: what one makes out there is real. Troops show only while an own unit stands by, and the tile is then up to date. When the unit leaves, the troops are gone and the tile is no longer updated for that player. In practice one senses things three steps away instead of two.

Rules: MOVEMENT_RULES.md, "Sight and memory".

## 2027-01-01 - A foreign border runs on into the mist

Decision (project owner): where a player has seen part of a foreign realm, its border is shown as it truly runs, a little way into the unseen land, so that the line disappears into the mist. An invented continuation is not enough. So the server tells whose those tiles are, and nothing else of them. Of a realm never seen nothing is told.

Rules: MOVEMENT_RULES.md, "Sight and memory".

## 2027-01-01 - Moving by press, hold and release

Decision (project owner): a unit goes straight to any tile within its reach. While the button is held the way is shown; the unit goes only on release, and a release outside the reach or on its own tile does nothing. The green symbols are removed. Moves over several turns wait.

The whole way is one action, so that the unit walks it without stops and the server alone chooses and judges the steps. The step rules are unchanged.

Rules: MOVEMENT_RULES.md, "World movement v1".
