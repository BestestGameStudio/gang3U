# Seismic Sense

Active-pulse rework in #908/#909 supersedes the former passive specialization from #902/#903 and its #907 timing revision.

- Base: 400px radius, 2s eased outward detection sweep, 4.2s total duration, 8s cooldown.
- Specialization: same active pulse, revealed targets take +75 percentage points incoming crit chance.
- Mastery: 800px radius and 6.3s total duration, retaining +75pp and the 8s cooldown.
- Signature: inherits Mastery and adds another +75pp while a revealed target is unalerted, evaluated per incoming hit. Total +150pp when both conditions hold. The old +20pp is removed.
- Crit chance adds to attacker chance under the existing global x2 baseline and uncapped tier system. No per-source damage multiplier.
- Every tier has a fixed cast origin, finite inner wave train and shared expiry when the last wave reaches the edge. Detection occurs only during the initial eased sweep. No passive/toggle or ON badge remains.
- Existing specialization resource path and upgrade IDs stay stable for saved progress. Upgrade quests remain 10 distinct detections per tier.
- Reveal is visual only, using existing animated enemy sprites. No AI sight/aggro/exploration changes. Signature reads real enemy awareness without forcing hit-to-alert transitions.
- Existing SpriteU icon/soft wave pixels and faint crisp outer boundary retained.

See [active crit implementation notes](seismic-active-crit.md) for awareness mapping and evidence.
