# Seismic active crit rework (#908)

Working plan: all tiers become active pulses. Base remains 400px/4.2s/8s cooldown. Specialization adds +75pp incoming crit on revealed targets. Mastery and Signature use 800px/6.3s/8s. Signature adds another +75pp while the revealed target is unalerted, checked per incoming hit. Remove old +20pp and passive/toggle behavior. Keep global chance tiers and x2 baseline unchanged.

Unalerted means not currently aware of or engaged with any hostile target. Search and pack-alert response count as alerted. Idle/patrolling does not. Add a read-only enemy awareness query, without changing AI or making Seismic alert enemies.

Implementation prepared and all-tier 400/800px visual preview accepted before committing. 69 local harnesses pass, including awareness, incoming crit, expiry and layout checks. CI and independent exact-head review remain required. Native video is a ring/timing preview, not a browser or live combat demonstration.

## Implementation notes

Existing specialization resource path `seismic_sense_aura.tres` and upgrade ID remain stable only for saved-tier compatibility; that resource is now an active pulse. Runtime aura/toggle paths and ON badge are removed. Mastery scales inner wave travel and launch interval by 1.5, keeping four waves and the final-wave expiry at 6.3s; outer expansion remains 2s.

Incoming bonuses retain independent deadlines across overlapping casts. Repeated casts do not add the same bonus multiple times; the strongest valid cast applies. Signature checks actual behavior awareness at damage calculation time. It does not invent an alert timer or force enemy AI to react to damage. Thus enemies whose AI remains unaware after a hit retain the extra bonus until their real awareness changes.

Awareness mapping: guards/patrol/migrate and Fishy use their engaged/hit state; red mustaches treat CHASE/SEARCH/ALERT as alerted; wolves use hunt/attack/combat-memory/pack-alert states; scorpions are unaware only while BURIED; desert squads are unaware during TRAVEL, alerted otherwise. Birds with a live resolved target are aware even while circling. Stateless chase/cover/barricader and bosses are aware when their resolved hostile target is live. No movement, sight, alert propagation or AI transitions are changed.
