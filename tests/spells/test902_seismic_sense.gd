extends SceneTree
var failures := 0
func check(ok: bool, label: String):
 print("[902] ", label, ": ", ok)
 if not ok: failures += 1
func _initialize(): run.call_deferred()
func run():
 var area := Node2D.new(); root.add_child(area); current_scene = area
 var player := load("res://game/player/player.tscn").instantiate() as Player; area.add_child(player); player.set_physics_process(false)
 var caster := player.get_node("SpellCaster") as SpellCaster; caster.set_process(false)
 var victim := load("res://game/enemies/enemy.tscn").instantiate() as Enemy; area.add_child(victim)
 victim.set_physics_process(false); victim.set_process(false); victim.position = Vector2(200, 0)
 var base := load("res://data/spells/seismic_sense.tres") as Spell
 var spec := load("res://data/spells/seismic_sense_aura.tres") as Spell
 var mastery := load("res://data/spells/seismic_sense_mastery.tres") as Spell
 var signature := load("res://data/spells/seismic_sense_signature.tres") as Spell
 for s in [base,spec,mastery,signature]: caster.unlock_spell(s)
 for i in SpellCaster.SLOT_COUNT: caster.clear_slot(i)
 check(base.seismic_duration == 4.2 and spec.seismic_duration == 4.2 and mastery.seismic_duration == 6.3 and signature.seismic_duration == 6.3, "tier durations")
 check(spec.seismic_radius == 400 and mastery.seismic_radius == 800 and signature.seismic_radius == 800, "tier radius")
 check([base,spec,mastery,signature].all(func(s):return s.cooldown==8), "all tiers active eight second cooldown")
 check(not SpellDescription.for_spell(spec).contains("Toggle") and SpellDescription.for_spell(spec).contains("75pp incoming crit"), "spec description active and seventy five")
 check(SpellDescription.for_spell(mastery).contains("6.3s") and SpellDescription.for_spell(signature).contains("another +75"), "higher tier description")
 var pulse := SeismicSense.spawn(caster, base); pulse.set_process(false)
 pulse._process(0.5);check(not victim.seismic_revealed(), "wait for eased edge contact")
 check(is_equal_approx(pulse.current_radius(), 175), "draw and detection eased radius")
 player.position=Vector2(-300,0);pulse._process(0.52);check(victim.seismic_revealed(), "fixed cast origin")
 victim._seismic_tick(3.17);check(victim.seismic_revealed(), "late contact lasts until common expiry")
 victim._seismic_tick(0.02);check(not victim.seismic_revealed(), "all reveals end at cast age four point two")
 pulse._process(1.0);check(pulse.current_radius()==400,"radius holds at max")
 pulse._process(1.0);check(not victim.seismic_revealed(),"no redetection after sweep")
 pulse._process(4.0);check(pulse.is_queued_for_deletion() and pulse.inner_wave_radii().is_empty(),"base finite train ends")
 player.position=Vector2.ZERO
 var guard:=EnemyBehaviorGuard.new();victim._behavior=guard
 victim.seismic_pulse(2.0,0.75)
 check(is_equal_approx(victim.seismic_crit_chance(),0.75),"spec incoming crit bonus")
 victim.seismic_pulse(1.0,0.75,0.75)
 check(is_equal_approx(victim.seismic_crit_chance(),1.5),"signature stacks unalerted bonus")
 guard.engaged=true;check(is_equal_approx(victim.seismic_crit_chance(),0.75),"per hit awareness removes extra bonus")
 guard.engaged=false;check(is_equal_approx(victim.seismic_crit_chance(),1.5),"unalerted state evaluated live")
 var mods:=DamageModifiers.new();mods.add(DamageModifier.crit(0.5))
 var receiver:=HitContext.receiver_modifiers(victim,HitContext.contact(victim.position))
 var rng:=RandomNumberGenerator.new();rng.seed=1
 var result:=DamageCalc.compute(10,mods,receiver,rng)
 check(result.crit_tier==2 and result.amount==30,"attacker plus incoming chance uses global tier baseline")
 victim._seismic_tick(1.01);check(is_equal_approx(victim.seismic_crit_chance(),0.75),"short signature expires without removing longer spec")
 victim._seismic_tick(1.0);check(not victim.seismic_revealed() and victim.seismic_crit_chance()==0,"all bonuses expire")
 var red:=EnemyBehaviorIdleChase.new();victim._behavior=red
 check(not victim.is_alerted(),"red idle unalerted")
 for state in [EnemyBehaviorIdleChase.State.CHASE,EnemyBehaviorIdleChase.State.SEARCH,EnemyBehaviorIdleChase.State.ALERT]:
  red._state=state;check(victim.is_alerted(),"red chase search and pack alert aware")
 var fishy:=EnemyBehaviorFishy.new();victim._behavior=fishy
 check(not victim.is_alerted(),"fishy idle unaware")
 fishy.engaged=true;check(victim.is_alerted(),"fishy engaged aware")
 var patrol:=EnemyBehaviorPatrol.new();victim._behavior=patrol
 check(not victim.is_alerted(),"patrol unaware while patrolling")
 patrol.engaged=true;check(victim.is_alerted(),"patrol engagement inherited")
 var squad:=DesertMustacheGroup.new();area.add_child(squad);squad.set_physics_process(false)
 var member:=Enemy.new();member.definition=victim.definition;squad.add_child(member);member.set_physics_process(false);member._behavior=EnemyBehaviorDesertMustache.new()
 check(not member.is_alerted(),"traveling squad unaware")
 squad.state=DesertMustacheGroup.State.SPREAD;check(member.is_alerted(),"combat squad aware")
 var wolf:=EnemyBehaviorWolf.new();victim._behavior=wolf
 check(not victim.is_alerted(),"wolf prowl unalerted")
 wolf.state=EnemyBehaviorWolf.HUNT;check(victim.is_alerted(),"wolf hunt alerted")
 var scorpion:=EnemyBehaviorScorpion.new();victim._behavior=scorpion
 check(not victim.is_alerted(),"buried scorpion unalerted")
 scorpion.state=EnemyBehaviorScorpion.State.BURROW_PURSUIT;check(victim.is_alerted(),"scorpion pursuit alerted")
 var master_pulse:=SeismicSense.spawn(caster,mastery);master_pulse.set_process(false);master_pulse._age=6.29
 check(not master_pulse.inner_wave_radii().is_empty(),"mastery last wave lasts six point three")
 master_pulse._process(0.02);check(master_pulse.is_queued_for_deletion(),"mastery expires with last wave")
 caster.assign_slot(0,spec);caster._cast_spell(spec)
 check(caster.cooldown_remaining(spec)==8,"specialization casts and starts cooldown")
 var count:=get_nodes_in_group("seismic_effects").size()
 var router:=SpellTriggerRouter.new()
 caster._consume_trigger_commands(router.sample(&"test",spec,true,false,0.01),&"test",true)
 check(get_nodes_in_group("seismic_effects").size()==count,"fresh press during cooldown does not toggle or recast")
 var progress:=SpellProgress.new();progress.caster_path=NodePath("../Player/SpellCaster");progress.upgrades=UpgradeCatalog.all();area.add_child(progress)
 var row:=progress.next_upgrade(base)
 for i in 20:progress._on_seismic_detected(base,victim)
 check(progress.qualification_count(row)==1,"distinct detection dedup")
 var saved:=progress.capture_run_state();progress.restore_run_state(saved)
 progress._on_seismic_detected(base,victim)
 check(progress.qualification_count(row)==1,"save restore preserves tier and dedup")
 caster.reset_seismic()
 check(get_nodes_in_group("seismic_effects").all(func(e):return e.is_queued_for_deletion()),"area reset cleans active pulses")
 area.queue_free();await process_frame;quit(1 if failures else 0)
