# play-gang3u: bots that beat the gang3U first-person bosses with real input

| Fight | Bot | Notes | Practice | Result |
|---|---|---|---|---|
| Forest Raptor | `scripts/raptor_bot.gd` (default) | this file | `scripts/batch.sh NAME N` | ~5/6 wins |
| Sunbound Sanctum | `scripts/sanctum_bot.gd` | `learnings-sanctum.md` | `BOT=sanctum_bot.gd scripts/batch.sh sanctum-NAME N` | 6/6 wins, 100 HP |

`scripts/run.sh OUT [RES] [RECORD]` plays one attempt with `$BOT` (default `raptor_bot.gd`); `scripts/summary.py`
summarises either bot's `result.json`; `scripts/post_discord.sh` posts a clip (only when asked).

# gang3U Forest Raptor (first-person "dino boss") - learnings

Status: BEATEN. Bot `scripts/raptor_bot.gd` wins ~5/6 attempts (batch c1, 2026-11-29), ~30s game time per fight.

## Setup that works (cloud container)
- Godot 4.5.1 linux zip -> /home/user/tools/Godot_v4.5.1-stable_linux.x86_64 ; `godot --headless --path . --import` once
  (it dirties some tracked `.import` files and adds untracked ones: restore with `git checkout -- . && git clean -fd assets docs`
  minus this skill folder when done; never commit them).
- Must run under `xvfb-run` (NOT `--headless`): the arena only plays while `Input.mouse_mode == CAPTURED`, and the headless
  display server never reports a captured mouse. `--rendering-driver opengl3` + llvmpipe is fine.
- `--fixed-fps 60` makes game time independent of wall time. At 640x360 without recording one fight takes ~25s wall.
- Two attempts in parallel on 4 cores (`scripts/batch.sh`).

## How the bot plays (input only)
- Menu: Down arrow (focus Sunbound -> Forest Raptor), Enter. Arena: left click captures the mouse, hold W until the fight
  spawns (4 m walked). Aim = InputEventMouseMotion with `relative`/`screen_relative` = angle / 0.0023 (MOUSE_SENSITIVITY).
  Fire = LMB/RMB button events, Q key; dash = Shift key event (`dash` is checked via `is_action_pressed` in
  `_unhandled_input`, so it must be a real key event, not Input.action_press). Movement = W/A/S/D key events, chosen by
  rotating the wanted world direction into the player's frame.
- It reads only on-screen tells: raptor positions, the orange (charge coming) / cyan (counter window) ring, the
  bite/tail pose of the brawl, the roar. Velocities for leading are estimated from position deltas.

## Mechanics that matter (from game/first_person/raptor.gd + enemy_behavior_raptor.gd)
- Boss 500 HP, 4 pack raptors 65 HP. Player 100 HP. Boss bite 18, pack bite 11.
- Raptors SIDESTEP fast shots (speed >= 650 px/s: Mana Shot 650, Water Shot 750) once the shot is inside their
  perception radius, but only in ORBIT/BRAWL. Fire Ball (520 px/s) is never sidestepped -> use Fire Ball (with lead)
  on orbiting raptors and on the brawling boss.
- While CHARGING they never dodge. Any hit while the ring is cyan = counter (bite cancelled, 0.18s i-frames).
  Charging raptor comes straight at you: aim directly at it, fire Mana Shot (fastest ready) -> Water -> Fire Ball.
- Countering the BOSS starts a 1s roar (you move at 55%, dash disabled) then a BRAWL of 4 attacks (bite, tail, bite,
  tail; beat 0.55s, impact 0.12s after the pose starts, reach 0.7 / 0.925 m). Boss pursues at 5.4 m/s > your 4 m/s.
  -> back-pedal straight away (S while aiming at it) and DASH inside the beat window: pose start + 0.03..0.11s.
  Dash i-frames are only 0.09s and cooldown 0.6s (> beat 0.55s), so SAVE the dash during the brawl (do not spend it
  on pack charges) and retry inside the window if the cooldown is not ready at +0.03s.
- Brawl hits are still the #1 damage source (2-4 per fight). Pack charge bites are #2.
- Not countering the boss while the pack is alive (`counter_boss_with_pack:0`) was WORSE (0/4): its charges land.
- Walls: arena radius 16 m; keep the strafe inside ~12 m and slide along the wall instead of into it.

## Attempt log
- a1: first run, no brawl handling -> lost, boss 222.
- b1 (counter all) 1/4, b2 (don't counter boss while pack alive) 0/4. Brawl hits 3-5 per fight.
- c1: dash reserved for brawl beats, retry within window -> 5/6 wins (hp left 35-46).

- rec1: recorded 1280x720 run -> WON, 35/100 HP, 36s game time, 15 counters (~8 min wall with Movie Maker).
  Encoded to 6 MB mp4 (crf 26) and posted to Discord (message 1576671565330911302).

## Record + post recipe
1. `scripts/run.sh OUT 1280x720 1` (writes OUT/run.avi; the bot quits 3s after the result screen, so the AVI is finalized).
   Check `OUT/result.json` has `"result":"2"` (WON). If lost, rerun; practice with `scripts/batch.sh NAME N '{params}'`.
2. `ffmpeg -y -i OUT/run.avi -c:v libx264 -preset slow -crf 26 -pix_fmt yuv420p -movflags +faststart -an OUT/raptor_win.mp4`
3. Look at a contact sheet (`-vf "fps=1/6,scale=640:-1,tile=3x2"`) and the last frames: "Forest Raptor defeated" panel.
4. `scripts/post_discord.sh "msg" OUT/raptor_win.mp4` (only when asked; disclose it is a bot driving real input).

## Ideas not yet tried
- Kite the brawl along the wall tangentially (never get pinned at r>12).
- Use Water Shot redirect to curve around a sidestep.
