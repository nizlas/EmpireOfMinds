import json, sys, math
from collections import defaultdict

def load(p):
    rows = json.load(open(p, encoding="utf-8"))
    by = defaultdict(list)
    for r in rows:
        by[r["fig"]].append(r)
    return by

def sub(a, b): return [a[i] - b[i] for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))

for path in sys.argv[1:]:
    print("=====", path.split("/")[-1])
    by = load(path)
    for fig, rows in by.items():
        if fig.startswith("Referens"):
            continue
        ground = min(min(r["Left_toe"][1], r["Right_toe"][1], r["Left_foot"][1], r["Right_foot"][1]) for r in rows)
        out = []
        for side in ["Left", "Right"]:
            slide = 0.0; slide_t = None; snap = 0.0; snap_t = None
            for a, b in zip(rows, rows[1:]):
                dt = b["t"] - a["t"]
                if dt <= 0 or dt > 0.1:
                    continue
                # support foot: toe within 1.5 cm of the lowest observed point
                if a[side + "_toe"][1] - ground < 0.015 and b[side + "_toe"][1] - ground < 0.015:
                    d = math.hypot(b[side + "_toe"][0] - a[side + "_toe"][0], b[side + "_toe"][2] - a[side + "_toe"][2]) / dt
                    if d > slide: slide, slide_t = d, a["t"]
                k = abs(b[side + "_knee_deg"] - a[side + "_knee_deg"]) / dt
                if k > snap: snap, snap_t = k, a["t"]
            out.append("%s slide %.3f u/s @%.2f knee %.0f deg/s @%.2f" % (side[0], slide, slide_t or -1, snap, snap_t or -1))
        # club axis in hand-local coordinates (constant by construction) and hand x axis vs world at t~3.0
        r = min(rows, key=lambda r: abs(r["t"] - 3.0))
        hb = r["hand_basis"]
        cl = r.get("club_y")
        loc = [round(dot(cl, hb[i]), 2) for i in range(3)] if cl else None
        print("%-12s %s | club in hand %s" % (fig, " ; ".join(out), loc))
