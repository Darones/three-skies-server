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

per = collections.defaultdict(list)
for s in samples:
    per[(s["who"], s["team"])].append(s)

goals = collections.Counter()
goals_atk = collections.Counter()
for s in samples:
    g = s.get("goal_kind", "?")
    goals[g] += 1
    goals_atk[g] += 1 if s["attack_target"] != "none" else 0

total = max(len(samples), 1)
attackable = sum(1 for s in samples if s["attack_target"] != "none")
in_range = sum(1 for s in samples if s["dist_ai_target"] >= 0 and s["dist_ai_target"] <= s["range"])
has_target = sum(1 for s in samples if s["dist_ai_target"] >= 0)

print("samples=%d attacks=%d" % (len(samples), len(attacks)))
print("attackable_target_samples %d/%d (%.0f%%)" % (attackable, total, 100.0*attackable/total))
print("enemy_within_range      %d/%d (%.0f%%)" % (in_range, total, 100.0*in_range/total))
print("has_ai_target           %d/%d (%.0f%%)" % (has_target, total, 100.0*has_target/total))
print("\ngoal_kind distribution (samples / share / with attackable target):")
for g, n in goals.most_common():
    print("  %-12s %4d  %5.1f%%   attackable %d" % (g, n, 100.0*n/total, goals_atk[g]))

print("\nper bot:")
for key, rows in sorted(per.items()):
    dp = [r["dist_player"] for r in rows]
    dat = [r["dist_ai_target"] for r in rows if r["dist_ai_target"] >= 0]
    rng = rows[0]["range"]
    inr = sum(1 for r in rows if r["dist_ai_target"] >= 0 and r["dist_ai_target"] <= rng)
    onp = sum(1 for r in rows if r["attack_target"] != "none")
    tg = collections.Counter(r.get("goal_kind") for r in rows)
    print("  %s team=%d range=%.1f  dist_player med=%.1f  enemy_in_range=%d/%d  attackable=%d/%d  goals=%s" % (
        key[0].encode("unicode_escape").decode(), key[1], rng,
        statistics.median(dp), inr, len(rows), onp, len(rows), dict(tg)))

bt = collections.Counter((a["who"].encode("unicode_escape").decode(), a["team"], a["on_player"]) for a in attacks)
print("\nattack log:", dict(bt))
