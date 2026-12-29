import json, sys, math
rows = json.load(open(sys.argv[1], encoding="utf-8"))
figs = ["A Floddalens", "B Skogsbygde", "C H", "E Kustens ar"]
def at(fig, t):
    rs = [r for r in rows if r["fig"].startswith(fig[:3])]
    return min(rs, key=lambda r: abs(r["t"] - t))
def ang(a, b):
    d = sum(x * y for x, y in zip(a, b)); d = max(-1, min(1, d)); return math.degrees(math.acos(d))
for t in [1.0, 2.4, 3.3, 4.3]:
    ref = at("A F", t)
    line = "t=%.1f" % t
    for f in figs:
        r = at(f[:3], t)
        hb = r["hand_basis"]; rb = ref["hand_basis"]
        line += " | %s handX %.0f handY %.0f handZ %.0f club %.0f" % (f[0], ang(hb[0], rb[0]), ang(hb[1], rb[1]), ang(hb[2], rb[2]), ang(r["club_y"], ref["club_y"]))
    print(line)
