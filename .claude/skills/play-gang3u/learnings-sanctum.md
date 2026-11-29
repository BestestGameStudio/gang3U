# gang3U Sunbound Sanctum (first-person desert statue boss) - learnings

Status: BEATEN. Bot `scripts/sanctum_bot.gd`. First ever attempt (t1, 2026-11-29) won with 100/100 HP, 53s game time
(phase 1 ~14s, phase 2 ~36s). Batch a: **6/6 wins, all at 100/100 HP** (no damage taken in any run).

Run it: `BOT=sanctum_bot.gd scripts/run.sh OUT 640x360 0` (one attempt) or
`BOT=sanctum_bot.gd scripts/batch.sh sanctum-NAME N '{params}'` (N attempts, 2 in parallel). Same setup as the raptor
(xvfb-run, opengl3, --fixed-fps 60; see learnings.md). ~50-60s wall per attempt at 640x360.

## How the bot plays (input only)
- Menu: focus starts on Sunbound -> Enter. Arena (`SunboundSanctum`): left click captures the mouse, hold W until the
  fight starts (4 m walked from z=9). Aim/fire/dash/move exactly as the raptor bot (mouse motion / 0.0023, LMB Fire Ball
  held, RMB Mana Shot held, Q Water Shot, Shift dash, WASD rotated into the player frame).
- Water Shot gotcha: pressing Q while your last Water Shot is still flying REDIRECTS it instead of casting. The bot taps
  Q twice when a live un-redirected shot exists (redirect toward the current aim, then a fresh cast).
- It reads only on-screen things: statue/general positions and poses, the red lane warnings (only once they start
  drawing, `clock >= warning_from`), flying spears, the purple transfer line + star, the move telegraphs (the HUD also
  names the move), the shield and the red bombardment circle.

## Mechanics that matter (game/first_person/sandstone_encounter.gd)
Boss 2400 HP total; phase 2 starts at <= 1800. Player 100 HP, walk 4 m/s, dash 1 m (0.09s i-frames, 0.6s cd).
Spells: Fire Ball 25 dmg/1.2s, 13 m/s, range 10.5 m; Mana Shot 8/0.35s, 16 m/s, 16 m; Water Shot 12/0.5s, 18.75 m/s, 32 m.

### Phase 1 (ring of 12 statues at r=12, you are fenced inside r=11.44)
- Only the possessed (orange halo) statue takes boss damage. Other statues have 90 HP; **don't break them**: each broken
  one heals the general 16 at phase 2 and makes its moves 6% faster and 8% harder. Shooting from near the centre never
  clips a neighbour.
- Every 1.5s ALL unbroken statues throw a spear (10 dmg) along a red lane drawn 1.5s ahead (grows in 0.7s).
  **Vision**: if you are within 7.2 m of any statue (= r > ~4.8 from the centre) and in its inward cone, every lane of
  the volley aims at you. Otherwise each lane goes to a random statue 4-8 slots away (random chords, many through the
  middle). -> stand at r <= 4 and dodge the chords. Real hit band ~0.52 m either side of the lane (3D distance 0.64 at a
  0.37 m height offset); the bot avoids 0.85.
- In 3D there is NO "behind the statue" spot (the 2D playbook's best spot): the fence is inside the ring.
- Possession: after 1-5 volleys, or 1s after the FIRST hit on a new host (stun), a purple line shows the next host for
  0.35s, then a purple star flies there at 9.5 m/s at shoulder height. Touching it = 16 dmg. **Shooting it** sends it
  back: the same statue is re-possessed and, since it is the same "episode host", further hits do not force another
  transfer. Leading the star with Mana Shot speed works; the host stayed the same statue all phase 1 in t1.
- Phase 1 is only 600 HP: ~12-14s with all three spells on the host.

### Phase 2 (the Sand General, 1800 HP + heals)
- Spawns at (0,0,-13). The red bombardment circle shrinks from r=16 to r=6 over 48s; outside it you take ~10 every
  2s..0.7s. The general is clamped to (circle - 1). Moves repeat in order 1..6 with a 40% chance of Spear Fan between.
  Each move: 0.65s recovery, windup (aim tracks you until 65% of the windup = "lock"), then the effect. Damage 18.
| Move | Effect (after windup) | Dodge used by the bot |
|---|---|---|
| Spear Fan (0) | 19 spears, 10 deg apart over +-90 deg from the locked aim, released over 0.36s | after lock, walk to 5 deg off the locked ray (between two spears) and stand still; >= 6.7 m needed for the gap to fit. Reactive spear dash as backup |
| Triple Dash (1) | 3 lunges of 2.04 m toward you (re-aimed each 0.56s beat), hit r 1.4 | keep > 6.5 m (orbit at 8.5) |
| Charged Sweep (2) | single-frame cone hit at +0.12s, reach 6.1 m, cos > 0.35 | stay > 6.6 m; if inside, back off + dash timed on the hit frame |
| Skybreak Slam (3) | jumps (untargetable above y 3), lands on the locked point, single-frame hit r 3.6 at +0.4s | keep strafing sideways during windup, after lock run straight away from the lock point, dash 0.04s before the hit frame if still < 4.2 m |
| Shield Bash (4) | 4.4 m lunge in 0.42s, hit r 1.65, knockback | keep > 6.5 m |
| Great Spear (5) | one fast spear (22 dmg) along the locked line | keep strafing sideways (never flip the strafe while a move is winding up) |
| Shield Plant (6) | a 2.2 m shield at 56% of the way to you, blocks shots, general heals 12/s for 5s | strafe harder around it; hold fire while the line of fire crosses the shield box |
- Orbit: tangential strafe around the general at 8.5 m (inside Fire Ball reach) with radial correction, flip the strafe
  direction when it would leave the circle (not while a move locks), slide along the circle edge.
- Reactive spear dash: for any flying spear whose path will cross us, dash when it is 0.6-1.6 m short of the entry
  point (dash press is processed next frame; i-frames cover ~5 frames).

## What worked / what failed
- Worked first time: centre standing + lane-chord dodging (sampled candidate spots, path timing check), star intercepts,
  per-move phase-2 dodges above. No run so far took ANY damage (8/8 wins at 100 HP), so nothing has failed yet.
- Candidate-spot dodging (phase 1): each frame score ~82 spots (current spot, current goal, 16 directions x 5 radii,
  clamped to r<=4): lane-band penalty weighted by how soon its spear arrives, a path check (sample points must not sit
  in a lane when its spear passes), plus small costs for distance to the home spot (2.5 m toward the host), travel and
  goal changes (stickiness).
- The orbit at 8.5 m is outside every melee reach (sweep 6.1, bash 6.0, triple dash 3.4), so only the Fan, Slam and
  Great Spear need active dodges; reactive spear dashes fired 1-3 times per fight.

## Attempt log
- t1 (single, 640x360): WON, 100 HP, 53.1s, phase 2 36.5s, 4 dashes, 0 hits.
- a (6 attempts, default params): 6/6 WON, all 100 HP, 49.5-57.4s total, phase 2 34.9-35.9s.
- rec1 (recorded 1280x720): WON, 100/100 HP, 51.1s game time (phase 2 36.4s), 3 dashes, 0 hits. ~25 min wall with
  Movie Maker, 234 MB AVI. crf 26 gave 10.1 MB (just over the 10 MB limit), crf 28 gave 7.8 MB.
- Raptor regression after parameterising run.sh (`BOT` default): won, 38 HP.

## Record recipe
1. `BOT=sanctum_bot.gd scripts/run.sh OUT 1280x720 1` -> OUT/run.avi, OUT/result.json (`"result":"2"` = won).
2. `ffmpeg -y -i OUT/run.avi -c:v libx264 -preset slow -crf 28 -pix_fmt yuv420p -movflags +faststart -an OUT/sanctum_win.mp4`
   (crf 26 lands just above 10 MB for a ~51s fight; use 28.)
3. Contact sheet `-vf "fps=1/8,scale=640:-1,tile=3x3"` + last frames: "The Sand General is defeated".

## Ideas not yet tried
- If the fight gets harder (later bot versions or game changes): the end of phase 2 (circle r=6 at 48s) would put
  you inside sweep reach; current DPS kills the general by ~36s so it has not mattered.
- Break a few statues deliberately? Fewer lanes in phase 1 but a stronger general: probably not worth it.
- Water Shot redirect to curve onto the star.
