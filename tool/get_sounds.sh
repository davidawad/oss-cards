#!/usr/bin/env bash
# Fetches the recorded sounds in packages/table_sound/assets. Needs curl, unzip and ffmpeg.
#
# Casino Audio, Interface Sounds and Music Jingles by Kenney (www.kenney.nl), all
# Creative Commons Zero: http://creativecommons.org/publicdomain/zero/1.0/
set -euo pipefail
out="$(cd "$(dirname "$0")/.." && pwd)/packages/table_sound/assets"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
from=https://opengameart.org/sites/default/files
for z in kenney_casino-audio kenney_interfaceSounds jingleSounds_Kenney; do
  curl -fsSL -A Mozilla/5.0 -o "$tmp/$z.zip" "$from/$z.zip"
  mkdir "$tmp/$z"; unzip -qo "$tmp/$z.zip" -d "$tmp/$z"
done
mkdir -p "$out"
# take NAME PEAK_DB MAX_SECONDS SOURCE...: one numbered file per source, trimmed of silence and levelled.
take() {
  local name=$1 peak=$2 max=$3 n=0 src file now; shift 3
  for src in "$@"; do
    n=$((n + 1)); file=$(find "$tmp" -name "$src.ogg" | head -1)
    local cut="silenceremove=start_periods=1:start_threshold=-45dB,atrim=0:$max,areverse,silenceremove=start_periods=1:start_threshold=-60dB,afade=t=in:d=0.03,areverse"
    now=$(ffmpeg -hide_banner -nostdin -i "$file" -af "$cut,volumedetect" -f null - 2>&1 | sed -n 's/.*max_volume: \(.*\) dB/\1/p')
    ffmpeg -hide_banner -nostdin -loglevel error -y -i "$file" -bitexact \
      -af "$cut,volume=$(awk "BEGIN{print $peak - ($now)}")dB" -ac 1 -ar 32000 -sample_fmt s16 "$out/$name-$n.wav"
  done
}
take cardSlide   -9 0.5 card-slide-1 card-slide-2 card-slide-4 card-slide-6
take cardPlace   -8 0.5 card-place-1 card-place-2 card-place-4
take cardShove  -10 0.6 card-shove-1 card-shove-2 card-shove-4
take cardFan    -10 0.8 card-fan-1
take shuffle    -10 1.6 card-shuffle
take chipLay     -8 0.4 chip-lay-1 chip-lay-2 chip-lay-3
take chipsStack  -7 0.4 chips-stack-1 chips-stack-3 chips-stack-4 chips-stack-5
take chipsToss   -7 0.4 chips-collide-1 chips-collide-2 chips-collide-3 chips-collide-4
take chipsScoop  -7 0.9 chips-handle-1 chips-handle-2 chips-handle-5
take dice        -9 0.7 dice-throw-1 dice-throw-3
take chime       -9 0.6 confirmation_002
take ding        -9 0.5 confirmation_001
take glass      -10 0.7 glass_004
take question   -10 0.5 question_003
take bong        -8 0.3 bong_001
take click      -12 0.1 tick_002
take buzz       -10 0.5 error_005
take fanfare     -9 1.6 jingles_STEEL10
