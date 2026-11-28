# Seismic edge and wave timing (#906)

Historical #907 behavior. The active-pulse rework in [#908 notes](seismic-active-crit.md) supersedes passive/toggle, radii and crit behavior below.

The previous 128px SpriteU frame was stretched across 1280/1920 world pixels, making its raster strokes broad and soft. Daniel chose to retain soft inner art and sharpen only the outer boundary, then approved the final working preview on November 28, 2026.

## Approved behavior

- Base and passive grow from the cast origin/current player position to full radius over 2 seconds with quadratic ease-out. Detection and passive crit use exactly that same current radius.
- Crisp 1.5px outer boundary, opacity 0.65 for base and 0.45 for passive. Adaptive tessellation avoids a visibly polygonal large circle.
- Inner waves reuse the outermost teal wave from approved SpriteU frame 11. A cached texture removes other pixels; no new artwork is authored.
- Waves launch every 0.6 seconds and travel for 2.4 seconds.
- Base emits at 0, 0.6, 1.2 and 1.8 seconds. No more waves launch once the first reaches the edge. The last reaches it at 4.2 seconds, ending the boundary and all base reveals together. Detection remains the initial outward sweep only, not a temporary aura. Cooldown remains 8 seconds.
- Passive keeps its outer boundary and looping inner waves until toggled off, death, unequip or area/load reset. It follows the player and keeps live detection membership.

## Evidence

The approved native preview shows both modes at night, with a zoomed-out camera so the full circle fits. It is a timing-accurate 10fps recording with enemies removed for visual clarity, not a browser gameplay or detection demo. The focused Seismic harness covers detection, eased radius, shared reveal expiry, finite base waves, persistent passive waves, crit and lifecycle behavior. Full checks and independent exact-head review are required before merge.
