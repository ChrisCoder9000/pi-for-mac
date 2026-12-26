#!/bin/bash
# B22. Two synthetic profiles, silent output and simulated capture devices only.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd)"
cd "$suite/../../.."
export CRA_APP="${CRA_APP:-$PWD/build/Pi.app}"
work=$(mktemp -d "${PI_PLAYER_ROOT:-/tmp}/pi-player.XXXXXX")
echo "Player results in $work"
mkdir -p "$work"/{home,tmp,Tests/Scenarios}
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
scenario="$work/Tests/Scenarios/pi-profile-player.scenario"
grep '^seed sidebar.json ' "$suite/../pi8-browser/pi-transfer-profiles.scenario" >"$scenario"
cat "$suite/profile.scenario" >>"$scenario"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/tmp/"
cd "$work"
# Mux an audio track for Chromium's media session detector. Only this process
# uses --mute-audio. Never change the system volume or route real input.
ffmpeg -v error -nostdin -i Tests/Fixtures/Pages/film.mp4 -f lavfi -i "sine=frequency=440:duration=60" \
  -af volume=0.01 -c:v copy -c:a aac -shortest Tests/Fixtures/Pages/pi-player.mp4
bash test-local.sh pi-profile-player
