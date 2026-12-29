import json, sys, math
yaw = math.radians(41.5)
face = (math.sin(yaw), math.cos(yaw))
def load(p, fig):
    return [r for r in json.load(open(p, encoding="utf-8")) if r["fig"].startswith(fig)]
g = load(sys.argv[1], sys.argv[3]); n = load(sys.argv[2], sys.argv[3])
t0, t1, step = float(sys.argv[4]), float(sys.argv[5]), int(sys.argv[6]) if len(sys.argv) > 6 else 2
def ground(rows): return min(min(r["Left_toe"][1], r["Right_toe"][1]) for r in rows)
gg, gn = ground(g), ground(n)
def fwd(r, s): return r[s + "_foot"][0] * face[0] + r[s + "_foot"][2] * face[1]
print("t      | GROUNDER: L ft_mm toe_mm knee fwd  R ft toe knee || NO GROUNDER: L ft toe knee  R ft toe knee")
nm = {round(r["t"], 2): r for r in n}
for i, r in enumerate(g):
    if not (t0 <= r["t"] <= t1) or i % step:
        continue
    m = min(n, key=lambda x: abs(x["t"] - r["t"]))
    def part(rr, gr):
        s = ""
        for side in ["Left", "Right"]:
            s += " %s %4.0f %4.0f %4.0f" % (side[0], (rr[side + "_foot"][1] - gr) * 1000, (rr[side + "_toe"][1] - gr) * 1000, rr[side + "_knee_deg"])
        return s
    front = "L" if fwd(r, "Left") > fwd(r, "Right") else "R"
    print("%.3f %s front=%s || %s" % (r["t"], part(r, gg), front, part(m, gn)))
