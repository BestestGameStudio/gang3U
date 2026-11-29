#!/bin/bash
# run.sh OUT_DIR [RES=1280x720] [RECORD=1]  -- one attempt, played by $BOT (default raptor_bot.gd = Forest Raptor;
#   BOT=sanctum_bot.gd plays Sunbound Sanctum).
# Needs: Godot 4.5.1 at $G (default /home/user/tools/Godot_v4.5.1-stable_linux.x86_64), xvfb-run.
# Writes OUT/bot.log, OUT/result.json, OUT/godot.log and (RECORD=1) OUT/run.avi.
OUT=${1:?out dir}; RES=${2:-1280x720}; REC=${3:-1}
G=${G:-/home/user/tools/Godot_v4.5.1-stable_linux.x86_64}
BOT=${BOT:-raptor_bot.gd}
REPO=$(cd "$(dirname "$0")/../../../.." && pwd)
mkdir -p "$OUT"; rm -f "$OUT"/result.json "$OUT"/run.avi
MOVIE=(); [ "$REC" = 1 ] && MOVIE=(--write-movie "$OUT/run.avi")
cd "$REPO" && GANG3U_OUT="$OUT" timeout ${TIMEOUT:-3600} xvfb-run -a -s "-screen 0 ${RES}x24" "$G" --rendering-driver opengl3 \
  --path . --resolution "$RES" --fixed-fps 60 "${MOVIE[@]}" \
  --script res://.claude/skills/play-gang3u/scripts/$BOT > "$OUT/godot.log" 2>&1
cat "$OUT/result.json" 2>/dev/null; echo
