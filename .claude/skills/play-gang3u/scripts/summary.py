import json, sys, collections
wins = 0
for d in sys.argv[1:]:
    try: r = json.load(open(d + "/result.json"))
    except Exception: print(d, "NO RESULT"); continue
    won = r["result"] == "2"; wins += won
    src = collections.Counter(h[2].split("(")[0] + "(" + h[2].split("(")[1][:3] if "(" in h[2] else "?" for h in r["hits"])
    print(f'{d.split("/")[-1]:12} {"WON " if won else "lost"} hp={r["hp"]:3} boss={r["boss_hp"]:3} t={r["t"]:6.1f} counters={r["counters"]:2} hits={dict(src)}')
print(f"wins {wins}/{len(sys.argv)-1}")
