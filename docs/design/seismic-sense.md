# Seismic Sense

Implemented in #903, with edge/wave timing revised in #907. Daniel approved the revised native preview on November 28, 2026.

- Base pulse: fixed cast origin, eases out to 640px over 2s. Detection occurs only during expansion. Finite inner waves and all base reveals end together at cast age 4.2s; late contacts receive only the remaining time. 8s cooldown.
- Specialization: press to toggle a player-centered 640px aura. Grows over 2s with detection bounded by the eased edge, then remains at full radius with looping inner waves until toggled off. One equipped slot. No held auto-refire.
- Mastery and Signature: 960px radius.
- Signature: +20 percentage points incoming crit chance against revealed targets, additive with other crit sources, without a new cap; global x2 baseline from #904/#905 gives tier damage.
- Aura reveal ends on exit or toggle off. Other timed reveals remain independent.
- Toggle resets off on death, area changes and load. No AI sight, aggro or exploration changes.
- Runtime outline samples existing enemy animation textures. No per-enemy outlined art assets.
- Thin white pulse edge, soft interior ripples and nested-ring icon match the approved preview.

See [edge and wave timing](seismic-ripple-sharpness.md) for #907 evidence and final timing details.
