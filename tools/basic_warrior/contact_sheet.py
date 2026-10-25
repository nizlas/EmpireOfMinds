"""Numbered review sheet of the five Basic Warrior images (basic-warrior-contact-sheet-v1).

    py -3.12 -I contact_sheet.py <images dir> <out png>

Places the five images side by side on a grey background with the number and
profile name above each, unchanged otherwise (scaled to a common height).
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ORDER = [
    ("1", "A Floddalens milis", "bw_v1_a_river_valley_militia"),
    ("2", "B Skogsbygdens jägarkrigare", "bw_v1_b_forest_hunter_warrior"),
    ("3", "C Höglandets byvakt", "bw_v1_c_highland_village_guard"),
    ("4", "D Slättens vandrande krigare", "bw_v1_d_dry_plains_wanderer"),
    ("5", "E Kustens arbetskrigare", "bw_v1_e_coastal_work_warrior"),
]


def main(argv: list[str]) -> int:
    src, out = Path(argv[0]), Path(argv[1])
    h = 900
    tiles = []
    for num, name, unit in ORDER:
        im = Image.open(src / f"{unit}__image.png").convert("RGBA")
        w = round(im.width * h / im.height)
        tiles.append((num, name, im.resize((w, h), Image.LANCZOS)))
    pad, head = 20, 70
    width = sum(t[2].width for t in tiles) + pad * (len(tiles) + 1)
    sheet = Image.new("RGBA", (width, h + head + pad), (150, 150, 150, 255))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("arial.ttf", 28)
    except OSError:
        font = ImageFont.load_default()
    x = pad
    for num, name, im in tiles:
        draw.text((x, 18), f"{num}  {name}", fill=(0, 0, 0, 255), font=font)
        sheet.alpha_composite(im, (x, head))
        x += im.width + pad
    sheet.convert("RGB").save(out)
    print(f"wrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
