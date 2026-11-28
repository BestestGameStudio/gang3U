extends SceneTree
var failures := 0
func check(ok: bool, label: String):
 print("[902] ", label, ": ", ok)
 if not ok: failures += 1
func _initialize(): run.call_deferred()
func run():
 var area := Node2D.new(); root.add_child(area); current_scene = area
 var player := load("res://game/player/player.tscn").instantiate() as Player; area.add_child(player)
 player.set_physics_process(false)
 var caster := player.get_node("SpellCaster") as SpellCaster; caster.set_process(false)
 var victim := load("res://game/enemies/enemy.tscn").instantiate() as Enemy; area.add_child(victim)
 victim.set_physics_process(false); victim.set_process(false); victim.position = Vector2(320, 0)
 var base := load("res://data/spells/seismic_sense.tres") as Spell
 var passive := load("res://data/spells/seismic_sense_aura.tres") as Spell
 var signature := load("res://data/spells/seismic_sense_signature.tres") as Spell
 check(SpellDescription.for_spell(base).contains("4.2s") and not SpellDescription.for_spell(base).contains("5s from"), "base description uses shared reveal expiry")
 check(SpellDescription.for_spell(passive).contains("over 2.0s") and SpellDescription.for_spell(passive).contains("Detection grows"), "passive description explains startup growth")
 for s in [base, passive, signature]: caster.unlock_spell(s)
 for i in SpellCaster.SLOT_COUNT: caster.clear_slot(i)
 caster.assign_slot(0, passive)
 var pulse := SeismicSense.spawn(caster, base); pulse.set_process(false)
 pulse._process(0.5); check(not victim.seismic_revealed(), "pulse waits for ring contact")
 check(is_equal_approx(pulse.current_radius(), base.seismic_radius * 0.4375), "edge uses eased radius before midpoint")
 player.position = Vector2(-300, 0)
 pulse._process(0.52); check(victim.seismic_revealed(), "pulse stays at cast origin")
 victim._seismic_tick(3.17); check(victim.seismic_revealed(), "late contact lasts until shared pulse end")
 victim._seismic_tick(0.02); check(not victim.seismic_revealed(), "timed reveal expires at 4.2s cast age")
 check(not pulse.is_queued_for_deletion(), "base outer line survives its sweep")
 check(pulse.inner_wave_radii().size() == 2, "finite waves begin staggered")
 pulse._process(1.0)
 check(is_equal_approx(pulse.current_radius(), base.seismic_radius), "base boundary stops at max radius")
 pulse._process(1.0)
 check(not victim.seismic_revealed(), "held base boundary does not redetect")
 pulse._process(4.0)
 check(pulse.is_queued_for_deletion(), "base boundary ends after finite train")
 check(pulse.inner_wave_radii().is_empty(), "finite waves finish without looping")
 player.position = Vector2.ZERO
 caster._cast_spell(passive)
 var aura := caster._seismic_aura; aura.set_process(false); aura._process(0.01)
 check(not victim.seismic_revealed() and not aura.affects(victim), "aura waits for growing boundary")
 aura._process(1.0)
 check(victim.seismic_revealed(), "aura reveals inside growing radius")
 aura._process(4.0)
 check(not aura.inner_wave_radii().is_empty(), "passive waves keep looping after base duration")
 check(not aura.is_queued_for_deletion(), "passive persists beyond base duration")
 victim.seismic_pulse(5)
 caster.reset_seismic(); check(victim.seismic_revealed(), "toggle off preserves timed reveal")
 victim._seismic_tick(5.01)
 caster.clear_slot(0); caster.assign_slot(0, signature); caster._cast_spell(signature)
 aura = caster._seismic_aura; aura.set_process(false); aura._process(2.0)
 var attack := DamageModifiers.new(); attack.add(DamageModifier.crit(0.8))
 var rng := RandomNumberGenerator.new(); rng.seed = 123
 var result := DamageCalc.compute(10, attack, HitContext.receiver_modifiers(victim, HitContext.contact(victim.position)), rng)
 check(result.crit_tier == 1 and result.amount == 20, "signature adds chance to global tier damage")
 var vulnerable := HitContext.receiver_modifiers(victim, HitContext.contact(victim.position))
 # Force the fractional roll below 0.2, proving Signature works without
 # any attacker crit source instead of inheriting a source multiplier.
 var rolled := false
 for seed_value in 100:
  rng.seed = seed_value
  var without_source := DamageCalc.compute(10, null, vulnerable, rng)
  if without_source.crit_tier == 1:
   rolled = without_source.amount == 20
   break
 check(rolled, "signature alone gives real x2 tier-one damage")
 aura._process(0.01)
 check(is_equal_approx(victim.seismic_crit_chance(), 0.2), "repeated reveals do not stack")
 victim.position = Vector2(961, 0); aura._process(0.01)
 check(not victim.seismic_revealed() and victim.seismic_crit_chance() == 0, "radius exit removes aura reveal and crit")
 victim.position = Vector2(320,0)
 var router := SpellTriggerRouter.new()
 caster._consume_trigger_commands(router.sample(&"test", signature, true, false, 0.01), &"test", true)
 check(not caster.seismic_active(signature), "fresh press toggles off")
 caster._consume_trigger_commands(router.sample(&"test", signature, true, false, 0.01), &"test", false)
 check(not caster.seismic_active(signature), "held press does not toggle repeatedly")
 caster._cast_spell(signature); caster.clear_slot(0); caster._process(0.0)
 check(not caster.seismic_active(signature), "unequip resets aura")
 var progress := SpellProgress.new(); progress.caster_path = NodePath("../Player/SpellCaster"); progress.upgrades = UpgradeCatalog.all(); area.add_child(progress)
 var row := progress.next_upgrade(base)
 for i in 20: progress._on_seismic_detected(base, victim)
 check(progress.qualification_count(row) == 1, "one enemy counted once per tier")
 for i in 9:
  var other := Enemy.new(); other.definition = victim.definition; area.add_child(other); other.set_physics_process(false)
  progress._on_seismic_detected(base, other)
 check(progress.qualification_count(row) == 10, "ten distinct enemies qualify tier")
 caster.assign_slot(0, signature); caster._cast_spell(signature)
 player.hp = 0; caster._process(0.0)
 check(not caster.seismic_active(signature), "death resets toggle")
 player.hp = player.max_hp
 caster._cast_spell(signature)
 var loader := AreaLoader.new(); area.add_child(loader); loader.player = player; loader.main_host = area
 loader._swap(Node2D.new())
 check(not caster.seismic_active(signature), "area swap resets toggle")
 var spec_row := progress.next_upgrade(passive)
 progress._on_seismic_detected(passive, victim)
 check(progress.qualification_count(spec_row) == 1, "next tier has its own detection count")
 var saved := progress.capture_run_state(); progress.restore_run_state(saved)
 progress._on_seismic_detected(passive, victim)
 check(progress.qualification_count(spec_row) == 1, "carry preserves same-enemy dedup")
 area.queue_free(); await process_frame; quit(1 if failures else 0)
