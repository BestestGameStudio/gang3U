# Seismic Sense

Implementation in progress for #902. Visuals and balance defaults approved by Daniel on November 28, 2026.

- Base pulse: fixed cast origin, expands to 640px in 1s, 5s reveal per enemy from wave contact, 8s cooldown.
- Specialization: press to toggle a player-centered 640px aura. One equipped slot. No held auto-refire.
- Mastery and Signature: 960px radius.
- Signature: +20 percentage points incoming crit chance against revealed targets, additive with other crit sources, without a new cap; global x2 baseline from #904/#905 gives tier damage.
- Aura reveal ends on exit or toggle off. Other timed reveals remain independent.
- Toggle resets off on death, area changes and load. No AI sight, aggro or exploration changes.
- Runtime outline samples existing enemy animation textures. No per-enemy outlined art assets.
- Thin white pulse edge, soft interior ripples and nested-ring icon match the approved preview.

Pending: implementation, focused checks, native working demo, independent exact-head review and green CI.
