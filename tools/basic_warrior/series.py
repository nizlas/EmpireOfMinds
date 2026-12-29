import json, sys, math
rows = [r for r in json.load(open(sys.argv[1], encoding="utf-8")) if r["fig"].startswith(sys.argv[2])]
t0, t1 = float(sys.argv[3]), float(sys.argv[4])
prev = None
for r in rows:
    if not (t0 <= r["t"] <= t1):
        prev = r
        continue
    s = "t=%.3f sw=%d" % (r["t"], r["swing"])
    for side in ["Left", "Right"]:
        toe = r[side + "_toe"]
        mv = 0.0
        if prev:
            mv = math.hypot(toe[0] - prev[side + "_toe"][0], toe[2] - prev[side + "_toe"][2]) * 1000
        s += " | %s y%.3f dxz%.1fmm knee%.0f" % (side[0], toe[1], mv, r[side + "_knee_deg"])
    print(s)
    prev = r
