"""Write the five locked Basic Warrior v1 unit definitions (one JSON each).

Version basic-warrior-definitions-v1. Run once before any image generation:

    py -3.12 -I tools/basic_warrior/make_definitions.py <out dir>

Refuses to overwrite an existing definition (a locked definition is never
silently rewritten); delete it explicitly if a new version is intended.
Stats are the existing unit_warrior values from
game/domain/content/unit_definitions.gd; no stat is derived from any image.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

TEMPLATE_VERSION = "basic-warrior-template-v1"
DEFINITIONS_VERSION = "basic-warrior-definitions-v1"
LOCKED_ON = "2026-10-24"

WARRIOR_STATS = {
    "source": "game/domain/content/unit_definitions.gd unit_warrior (client); server/app/domain/content/unit_definitions.py warrior",
    "id_reused_for_stats": "unit_warrior",
    "hp": 100,
    "production_cost": 40,
    "production_cost_server": 2,
    "movement": 2,
    "melee_strength": 20,
    "ranged_strength": 0,
    "attack_range": 0,
    "cargo_capacity": 0,
    "tags": ["military", "land", "melee", "baseline"],
    "variation_frame": None,
    "gap": "No power-band or stat-variation mechanism exists in client or server on 2026-10-24. All five keep the warrior stats unchanged; the profiles are visual design intentions only and gameplay variation remains open. The client/server production_cost difference (40 vs 2) is pre-existing and not touched here.",
}

COMMON_PROTECTION = "No armour of any kind: no metal, no helmet, no shield, no padded or quilted protective layer, no bracers or gloves. Ordinary clothing only, matching the warrior definition, which grants no protection beyond its stats."

PROFILES = [
    {
        "unit_id": "bw_v1_a_river_valley_militia",
        "profile": "A",
        "name": "River-valley militia",
        "historical_context": "An early river-valley farming society at the very start of its history; warm summers, mild winters; grain fields, flax and clay; fighters are farmers called up as a part-time militia. Permitted materials: woven flax and wool, vegetable-tanned leather, wood, bone; no metal.",
        "body_build": "Average height, compact and broad, moderately muscular from field work, robust thick forearms and a solid torso, clearly sturdy but without bodybuilder proportions.",
        "clothing_design": "A short undyed natural-coloured woven tunic ending above the knee with side slits, a simple sleeveless ochre over-garment of plain woven cloth on top, a woven belt, and simple leather sandals. Bare arms below short sleeves, bare lower legs.",
        "materials_and_protection": "Woven flax and wool, vegetable-tanned leather. " + COMMON_PROTECTION,
        "identity_details": "Adult man in his thirties, round weathered face, short dark hair, short stubble, warm light-brown skin.",
        "palette_and_details": "Natural undyed off-white tunic with a large ochre over-garment field; a brown belt; no jewellery; one simple stitched hem line as the only decoration.",
        "visual_stat_rationale": "The farming society's practical, cheaply equipped first troop: a working body and everyday cloth, nothing that suggests training beyond a militia call-up.",
    },
    {
        "unit_id": "bw_v1_b_forest_hunter_warrior",
        "profile": "B",
        "name": "Forest hunter-warrior",
        "historical_context": "A forest-edge hunting and gathering people at the very start of its history; cool damp woodland; game, wood and plant fibres; fighters are hunters who also defend the band. Permitted materials: soft leather, woven plant fibre and wool, wood, bone; no metal.",
        "body_build": "Average height, slim and sinewy with lean defined muscles, narrower shoulders, long lean forearms and calves.",
        "clothing_design": "A short close-fitting green-brown tunic ending at mid-thigh, simple fitted trousers or leg wraps tied below the knee, and soft leather shoes. Short sleeves leave the forearms and wrists bare. No cloak, no fur over the shoulders or hands.",
        "materials_and_protection": "Soft tanned leather, woven plant fibre and wool. " + COMMON_PROTECTION,
        "identity_details": "Adult man in his twenties, narrow face with high cheekbones, shoulder-length straight black hair tied back at the nape, no beard, light olive skin.",
        "palette_and_details": "Mossy green-brown tunic as the large field, darker brown leg wraps, a thin leather cord belt; one plain bone toggle at the neck; nothing shiny.",
        "visual_stat_rationale": "Light gear and freedom of movement read through a lean build and close-fitting clothes; this does not imply higher gameplay mobility, the stats are the warrior's.",
    },
    {
        "unit_id": "bw_v1_c_highland_village_guard",
        "profile": "C",
        "name": "Highland village guard",
        "historical_context": "A highland herding village at the very start of its history; cold winters, stony pastures; sheep, wool and timber; a few strong villagers stand guard over the herds. Permitted materials: coarse wool, felt, leather, wood; no metal.",
        "body_build": "Medium height, heavily built, clearly muscular upper arms and shoulders, a thick neck and a deep chest; powerful but believable.",
        "clothing_design": "A short coarse woven wool tunic ending above the knee with free bare wrists, simple fitted wool leg garments, sturdy laced leather shoes, and a wide plain leather belt. Sleeves end above the elbow.",
        "materials_and_protection": "Coarse wool and felt, thick leather. " + COMMON_PROTECTION,
        "identity_details": "Adult man in his forties, square face with a broad nose, short reddish-brown beard, short wavy hair, fair ruddy skin.",
        "palette_and_details": "Muted grey wool as the large field with rust-red bands at the tunic hem and sleeve ends; a dark brown belt; no metal fittings.",
        "visual_stat_rationale": "Physically powerful but still simply equipped: strength shows in the body, not in gear, and confers no stat advantage over the warrior definition.",
    },
    {
        "unit_id": "bw_v1_d_dry_plains_wanderer",
        "profile": "D",
        "name": "Dry-plains wandering warrior",
        "historical_context": "A semi-nomadic people of dry grassy plains at the very start of its history; hot sun, scarce water; herds and woven grass and wool; fighters travel light between seasonal camps. Permitted materials: light woven wool and plant fibre, leather, wood; no metal.",
        "body_build": "Taller than the others within the normal adult range, slim and long-limbed with modest muscle mass, narrow hips, long shins and forearms.",
        "clothing_design": "A light short tunic with side slits ending above the knee, airy simple loose leg garments gathered at the ankle, and sandals. Sleeveless or very short sleeves, bare arms. No long fluttering cloth, no head cloth tails.",
        "materials_and_protection": "Light woven wool and plant fibre, leather sandals. " + COMMON_PROTECTION,
        "identity_details": "Adult man in his late twenties, long narrow face, close-cropped black hair, a thin moustache, deep brown skin.",
        "palette_and_details": "Sand-coloured tunic and leg garments as the large field with one limited red-brown band across the chest; a narrow woven belt; no jewellery.",
        "visual_stat_rationale": "Low equipment burden and adaptation to a warm climate, shown through long bare limbs and pale light cloth, with the warrior's stats unchanged.",
    },
    {
        "unit_id": "bw_v1_e_coastal_work_warrior",
        "profile": "E",
        "name": "Coastal settlement work-warrior",
        "historical_context": "A small coastal fishing and boat-building settlement at the very start of its history; wind and salt; fish, rope and timber; ordinary workers are mobilised when raiders come. Permitted materials: woven wool and plant fibre, rope, leather, wood; no metal.",
        "body_build": "Medium height, fuller torso with a slight belly, robust heavy forearms from rope and oar work, less defined muscles than a trained fighter, sturdy legs.",
        "clothing_design": "A short blue-grey woven tunic ending above the knee with sleeves rolled up above the elbow, simple knee-length leg garments, and practical low leather shoes. Forearms and wrists bare.",
        "materials_and_protection": "Woven wool and plant fibre, leather shoes. " + COMMON_PROTECTION,
        "identity_details": "Adult man in his late thirties, broad weathered face, curly dark-blond hair, a full short beard, tanned light skin.",
        "palette_and_details": "Blue-grey tunic as the large field with one simple woven border pattern along the hem; undyed knee-length leg garments; a rope belt.",
        "visual_stat_rationale": "An everyday worker mobilised for battle, shown respectfully through practical work clothes and a working body, not a caricature or a lesser class of person.",
    },
]


def main(argv: list[str]) -> int:
    out = Path(argv[0])
    out.mkdir(parents=True, exist_ok=True)
    for p in PROFILES:
        path = out / f"{p['unit_id']}.json"
        if path.exists():
            print(f"refused: {path} exists (locked definitions are never overwritten)", file=sys.stderr)
            return 2
    for p in PROFILES:
        definition = {
            "definitions_version": DEFINITIONS_VERSION,
            "template_version": TEMPLATE_VERSION,
            "locked_on": LOCKED_ON,
            "status": "LOCKED BEFORE IMAGE GENERATION. MVP trial; not a production unit.",
            "unit_id": p["unit_id"],
            "profile": p["profile"],
            "name": p["name"],
            "role": "Basic Warrior: first fighting troop, early melee infantry with a separate one-handed wooden club.",
            "gameplay_stats": WARRIOR_STATS,
            "protection_level": "none beyond ordinary clothing",
            "sex_and_age": "adult man (first trial keeps all five adult men to limit rig variables; not a limit of the archetype)",
            "fields": {k: p[k] for k in (
                "historical_context", "body_build", "clothing_design", "materials_and_protection",
                "identity_details", "palette_and_details", "visual_stat_rationale")},
            "body_contract": "riggable neutral A-pose, five separated fingers per hand, bare wrists, limbs separated in silhouette; height varies only within the normal adult range and is not normalised away",
            "shared_profiles": {
                "animation": "Meshy Left_Slash (swing) and Idle_3, retargeted by Godot import to the shared humanoid skeleton",
                "weapon": "res://assets/prototype/3d/equipment/wooden_club/wooden_club.glb with the one-handed palm-socket fallback",
            },
        }
        path = out / f"{p['unit_id']}.json"
        path.write_text(json.dumps(definition, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"locked {path.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
