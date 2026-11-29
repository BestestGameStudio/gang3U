# Raptor roar screenshake

Issue #911. Add a brief decaying camera-offset shake at the boss roar start.
Keep camera follow and boss-focus positioning unchanged. Keep all AI, damage,
roar duration, movement restriction and audio unchanged. Use existing art.

A working visual clip must be approved before the implementation commit.

Final preview: 7px per-axis maximum offset, decays linearly to zero over the
existing 1s roar. Offset ticks even during boss-focus and resets exactly to zero.
Uses a camera-local RNG, not the gameplay RNG. Daniel accepted the working
clip at22:53:46 Nov28 before the implementation commit.

Validation: full69-harness suite passes on Godot4.5.1, plus six scratch checks
cover bounds, visible offset, zero cleanup, focus overlap and invalid input.
