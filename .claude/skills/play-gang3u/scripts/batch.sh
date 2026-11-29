#!/bin/bash
# [BOT=sanctum_bot.gd] batch.sh NAME N 'PARAMS_JSON' -- N headless-ish (640x360, no recording) attempts, 2 in parallel;
# prints a summary. BOT defaults to raptor_bot.gd (see run.sh).
NAME=$1; N=${2:-4}; PJ=${3:-}
D=$(dirname "$0"); P=${GANG3U_PLAY:-/home/user/gang3u-play}
for i in $(seq 1 $N); do echo $i; done | xargs -P 2 -I{} env GANG3U_PARAMS="$PJ" TIMEOUT=900 BOT="${BOT:-raptor_bot.gd}" "$D/run.sh" "$P/$NAME-{}" 640x360 0 >/dev/null
python3 "$D/summary.py" "$P"/$NAME-*
