import json, sys, statistics, collections

path = sys.argv[1]
lines = open(path, encoding="utf-8", errors="replace").read().splitlines()

def block(start, end):
    out, on = [], False
    for ln in lines:
        if ln.strip() == start:
            on = True; continue
        if ln.strip() == end:
            break
        if on and ln.strip().startswith("{"):
            try:
                out.append(json.loads(ln))
            except Exception:
                pass
    return out

samples = block("DIAG_SAMPLES_BEGIN", "DIAG_SAMPLES_END")
attacks = block("DIAG_ATTACKS_BEGIN", "DIAG_ATTACKS_END")
total = max(len(samples), 1)

print("samples=%d attacks=%d player_dead_samples=%d" % (
    len(samples), len(attacks), sum(1 for s in samples if s.get("player_dead"))))

inr = [s for s in samples if s.get("in_range_player")]
inr_front = [s for s in inr if s.get("dot_player", -1) >= 0]
inr_behind = [s for s in inr if s.get("dot_player", -1) < 0]
attackable = [s for s in samples if s["attack_target"] != "none"]
print("player_in_attack_range      %d/%d (%.0f%%)" % (len(inr), total, 100.0*len(inr)/total))
print("  ...player_in_FRONT (dot>=0) %d/%d (%.0f%% of in-range)" % (
    len(inr_front), len(inr), 100.0*len(inr_front)/max(len(inr),1)))
print("  ...player_BEHIND (dot<0)    %d/%d (%.0f%% of in-range)" % (
    len(inr_behind), len(inr), 100.0*len(inr_behind)/max(len(inr),1)))
print("attackable_target_samples   %d/%d (%.0f%%)" % (len(attackable), total, 100.0*len(attackable)/total))

if inr:
    dots = [s["dot_player"] for s in inr]
    stops = [s for s in inr if s.get("moving", 1.0) < 0.3]
    print("median dot(to player) while in range = %.2f" % statistics.median(dots))
    print("in-range samples where bot is nearly stopped (|v|<0.3): %d/%d" % (len(stops), len(inr)))
    if stops:
        print("  of those, player behind: %d (%.0f%%)" % (
            sum(1 for s in stops if s["dot_player"] < 0), 100.0*sum(1 for s in stops if s["dot_player"] < 0)/len(stops)))

goals = collections.Counter(s.get("goal_kind", "?") for s in samples)
print("\ngoals:")
for g, n in goals.most_common():
    print("  %-12s %4d  %5.1f%%" % (g, n, 100.0*n/total))

per = collections.defaultdict(list)
for s in samples:
    per[(s["who"], s["team"])].append(s)
print("\nper bot:")
for key, rows in sorted(per.items()):
    dp = [r["dist_player"] for r in rows]
    rng = rows[0]["range"]
    inr_rows = [r for r in rows if r["in_range_player"]]
    behind = [r for r in inr_rows if r["dot_player"] < 0]
    print("  %s t=%d rng=%.1f distP_med=%.1f in_range=%d behind=%d attackable=%d/%d" % (
        key[0].encode("unicode_escape").decode(), key[1], rng, statistics.median(dp),
        len(inr_rows), len(behind), sum(1 for r in rows if r["attack_target"] != "none"), len(rows)))
bt = collections.Counter((a["who"].encode("unicode_escape").decode(), a["team"], a["on_player"]) for a in attacks)
print("\nattack log:", dict(bt))
