# Basic Warrior — generation template and five-figure MVP trial (v1)

Template version: `basic-warrior-template-v1` (owner's
`Basic_Warrior_prompt_template_v1.txt`, 1.0, 2026-10-24, introduced here in the
repository's English).
**Historical (since 2026-12-29).** New warriors use `basic-warrior-template-v2` and the
one-warrior chain, [ASSET_PROVIDER_PIPELINE.md](../ASSET_PROVIDER_PIPELINE.md) §7. This
version, its locked definitions and prompts stay unchanged as provenance.
Status: **MVP trial template.** Not a production certificate, not the strict
hand-fixture certification track. Saving this template orders no generation.

Machine-readable parts:

| part | path |
|---|---|
| image prompt (fixed block with `{{fields}}`) | `tools/basic_warrior/basic_warrior_image_prompt_v1.txt` |
| shared fixed contract (art direction, A-pose, provider parameters) | `tools/basic_warrior/basic_warrior_shared_contract_v1.json` |
| renderer (fills fields, refuses unresolved placeholders, hashes) | `tools/basic_warrior/render_prompts.py` |
| locked unit definitions and rendered prompts | `game/artifacts/basic_warrior_v1/` |

The prompt is sent through the existing chain unchanged: `character-image
--prompt-file <rendered prompt> --prompt-version basic-warrior-template-v1/<unit>`
(prompt bytes hashed into the plan), then `character-3d`, then `autorig`, each
behind the existing paid-call barriers and human-confirmation gates. No parallel
schema is introduced; the definition files follow the C2t.5 locked-definition
layout (`artifacts/assetgen/experiments/c2t5/n1/n1_locked_definition.json` in the
C2t.5 experiment tree).

## 1. Role and authority

Basic Warrior is the first fighting troop: simply equipped melee infantry with a
separate one-handed club. It should read as an early, resource-poor warrior, not
a later professional elite.

The unit definition and the match's historical context decide stats and
appearance **before** image generation. The image never decides stats
afterwards. Appearance signals the role and relative traits; it need not be an
exact visual readout of each number.

Use the existing gameplay fields, scale and balance rules. Do not invent new
production stats or power bands. Where controlled stat variation is not yet
implemented (true on 2026-10-24: no power-band or stat-variation mechanism exists
in client or server), keep the existing warrior stats in this MVP trial, label
the profiles as visual design intentions and report the gap. That is not
evidence of working stat generation.

The five profiles below are alternative historical interpretations of the same
starting troop, not five tech levels or elite grades. In a production match the
design follows that match's context; the demo figures may come from five
separate test histories.

## 2. Input locked before generation

* `unit_id`, `template_version`, definition hash.
* `historical_context`: starting era, climate, resources, society, permitted materials.
* `gameplay_stats`: existing fields and values with their source and any validated variation frame.
* `body_build`: height within the rig family's range, breadth, musculature, proportions.
* `clothing_design`: cut, layers, colours, texture, simple decoration.
* `protection_level`: the protection actually permitted; clothing must not depict more armour than the definition allows.
* `identity_details`: adult age, face, hair, individual traits.
* `visual_stat_rationale`: how the design expresses the definition.
* body contract, asset constraints and the shared animation/weapon profile from the repository.

Do not steer combat ability through ethnicity, skin colour or sex. Let materials,
equipment, physical training and military organisation carry the design
message. More muscular does not automatically mean stronger overall.

## 3. Fixed and variable

Fixed: the same early combat role, overall image style, riggable A-pose, framing,
neutral light, separate weapons, reusable animation library. Body scale follows
the family contract; normalisation must not erase intended permitted height
variation.

Variable: plausible musculature and build, face/hair, clothing cut, palette,
materials and craft details that follow the history. Variation must show in the
game-camera silhouette and large colour fields, not only in small ornaments.

Permitted: short tunics and other plausible garments that leave room for leg
movement. A tunic is not a rejection category; judge actual separation and
deformation. Avoid in the first batch long hanging garments, cloaks, gloves and
bulky wrist guards that complicate the hand/rig test.

## 4. Reusable image prompt

Replace every `{{field}}` from the locked definition; never send an unresolved
placeholder (the renderer refuses). Reuse exactly the same fixed block for all
five figures. Model names and API parameters are stored separately
(`basic_warrior_shared_contract_v1.json`) and are not locked provider choices of
this template.

The block is `tools/basic_warrior/basic_warrior_image_prompt_v1.txt`, verbatim
from the owner's template §4.

## 5. The first five variation profiles

All materials are proposals checked against the starting era. The starting
warrior predates the bronze-armed warrior unit, so the definitions use no metal
fittings at all. No profile may smuggle in armour or technology advantages.

| profile | build | clothing and palette | design intention |
|---|---|---|---|
| A — river-valley militia | compact, broad, moderately muscular, robust without bodybuilder proportions | short undyed woven tunic with side slits, simple ochre over-garment, woven belt, sandals | the farming society's practical, cheaply equipped first troop |
| B — forest hunter-warrior | slimmer, sinewy, narrower shoulders | short green-brown tunic, simple trousers or leg wraps, soft leather shoes; no cloak or fur over the hands | light equipment and freedom of movement, not automatically higher gameplay mobility |
| C — highland village guard | medium height, heavily built, clearly muscular upper arms and shoulders | short coarse woven tunic with free wrists, simple leg garments, sturdy shoes, wide plain belt; muted grey with rust-red details; no metal armour | physically powerful but still simply equipped |
| D — dry-plains wandering warrior | taller within the family range, slim and long-limbed, modest muscle | light short tunic with slits, airy simple leg garments, sandals; sand colour with one limited red-brown field; no long fluttering cloth | low equipment burden and adaptation to a warm climate |
| E — coastal settlement work-warrior | medium height, fuller torso, robust forearms, less defined muscle than C | short blue-grey woven tunic with rolled sleeves, simple knee-length leg garments, practical shoes, one simple woven border pattern | an ordinary worker mobilised for battle, not a caricature or a lesser class of person |

Face, hair and skin tone vary naturally across profiles without being tied to
strength or any gameplay value. The first trial keeps all five as adult men to
limit simultaneous rig variables; that is not a permanent limit of the archetype.

## 6. Map demo and visual MVP assessment

All five stand side by side on a flat part of the real map, facing the same way,
far enough apart for the whole club swing. Same club asset and one shared
proportion/shaft rule, no per-figure hand adjustments. All five play the same
existing swing animation in phase from one demo clock: ready → swing → recovery
→ short pause → repeat. No locomotion during the comparison loop; anchors are
locked and root motion is handled consistently. The synchronisation is a
viewing mode only, not gameplay.

Camera: pan along the row, orbit around it, zoom from normal game zoom to
inspection distance, reset to show the whole row. Reuse existing controls, show
them briefly, add pause/resume and a shared phase reset. Not the hand diagnostic
scene, not still images only.

MVP criteria: clearly varied but coherent appearance; understandable swing; the
club follows the hand without visible jumps; no gross collapse, detached parts or
interpenetration that disturbs at normal game camera. Small contact gaps and
close-up flaws may be accepted and documented. Silhouette and motion weigh more
than exact nail/pad contact.

Use the best existing general grip/attachment solution. A simple fallback is
allowed when labelled as such; it is not an approved advanced grip certificate.
No hidden per-unit offsets or hand-authored poses to rescue single figures. An
identical fallback figure does not count as a successful varied generation.

Report every attempt's outcome; never drop failures silently. End the trial with
an MVP assessment and remaining flaws, not new open-ended compiler or pose-search
loops.

## 7. Reuse without new generation calls

Save the actual images, models, textures, rigs, locked definitions, final
prompts, provider parameters and job references, bound by version and content
hashes plus references to the animations and equipment needed. No credentials or
signed access links in the package. For this trial a local five-figure demo
package that restarts without provider access is enough. Missing files raise a
clear error or a labelled fallback, never a silent paid regeneration.

Production direction (not built here): a generated content package holding the
chosen history's tech tree, stats, unit definitions and assets; a new match can
pick a new set or reuse a saved one. Map seed and saved match progress are
separate choices; a seed or prompt alone never replaces saved generation results.

## 8. Relation to strict certification

The strict hand-fixture certification track (`docs/EQUIPMENT_INTERACTION.md`,
C2t.x) is kept as a future track and is not a condition for this trial. The
five-figure trial is a separate MVP decision (`docs/DECISION_LOG.md`, Basic
Warrior MVP entry).

## 9. Game integration (MVP, 2026-10-25)

The owner accepted the demo as the MVP. Its behaviour runs in the game's unit
path behind the dev override `EOM_BASIC_WARRIOR_MODELS` from one module shared
with the demo (`docs/UNITS.md`, Basic Warrior MVP figures; `docs/DECISION_LOG.md`,
2026-10-25 entry). It is still an MVP: the grip is not certified. D is missing only
from the v1 package; the Smart Topology re-run (`game/artifacts/basic_warrior_v2/`)
has all five.
