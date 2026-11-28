extends SceneTree
var failures := 0
func check(ok: bool, label: String):
 print("[904] ", label, ": ", ok)
 if not ok: failures += 1
func _initialize(): run.call_deferred()
func run():
 var rng := RandomNumberGenerator.new(); rng.seed = 7
 check(DamageCalc.compute(10, null, null, rng).amount == 10, "no sources stays normal")
 for tier in 4:
  var source := DamageModifiers.new(); source.add(DamageModifier.crit(float(tier)))
  var hit := DamageCalc.compute(10, source, null, rng)
  check(hit.crit_tier == tier and hit.amount == 10 * (tier + 1), "global tier %d damage" % tier)
 var summed := DamageModifiers.new();summed.add(DamageModifier.crit(0.8));summed.add(DamageModifier.crit(0.2))
 check(DamageCalc.compute(10, summed, null, rng).amount == 20, "independent chance sources sum")
 summed.add(DamageModifier.crit(1.0));summed.add(DamageModifier.amp(0.5))
 var defense := DamageModifiers.new();defense.add(DamageModifier.reduction(0.5))
 check(DamageCalc.compute(10, summed, defense, rng).amount == 22, "AMP tier reduction order then truncate")
 var counts := [0, 0, 0]
 for i in 1000:
  var tier := DamageCalc.roll_crit_tier(1.3, rng)
  if tier < 1 or tier > 2: failures += 1
  else: counts[tier] += 1
 check(counts[1] > 600 and counts[2] > 200 and counts[2] < 400, "130 percent rolls tier one or two")
 await process_frame
 quit(1 if failures else 0)
