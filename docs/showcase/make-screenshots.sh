#!/usr/bin/env bash
# Draws the pictures in docs/showcase and the store listings. Needs flutter and ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$PWD/docs/showcase tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for app in poker figgie pool; do mkdir -p "$tmp/$app"; (cd apps/$app && SHOTS=$tmp/$app flutter test test/screens_test.dart); done
small() { ffmpeg -hide_banner -loglevel error -y -i "$1" -vf scale=412:-1 -pix_fmt rgb24 "$out/$2.png"; }
small "$tmp/poker/table-night.png" poker-table
small "$tmp/poker/events.png" poker-events
small "$tmp/poker/chance.png" poker-chance
small "$tmp/poker/hand-report.png" poker-report
small "$tmp/poker/rulebook-hands.png" poker-hands
small "$tmp/figgie/market-night.png" market
wide() { ffmpeg -hide_banner -loglevel error -y -i "$1" -vf scale=800:-1 -pix_fmt rgb24 "$out/$2.png"; }
wide "$tmp/pool/mid-aim.png" pool-aim
wide "$tmp/pool/break-strike.png" pool-break
small "$tmp/pool/locker-cue.png" pool-cues
small "$tmp/pool/locker-table.png" pool-tables
small "$tmp/figgie/reveal-night.png" market-reveal
small "$tmp/figgie/report-prices.png" market-report
i=(); for t in neon speakeasy sakura terminal desert jungle; do i+=(-i "$tmp/poker/table-$t.png"); done
ffmpeg -hide_banner -loglevel error -y "${i[@]}" -filter_complex "hstack=inputs=6,scale=1236:-1" -pix_fmt rgb24 "$out/themes.png"
ffmpeg -hide_banner -loglevel error -y -i "$out/poker-table.png" -i "$out/market.png" \
  -filter_complex "[0]pad=iw+16:ih:0:0:0x0C0F12[a];[a][1]hstack" -pix_fmt rgb24 "$out/hero.png"
store() { dir=apps/$1/fastlane/metadata/android/en-US/images/phoneScreenshots; shift; rm -f "$dir"/*.png; n=1
  for f in "$@"; do cp "$f" "$dir/$n.png"; n=$((n + 1)); done; }
store poker "$tmp"/poker/{table-night,chance,events,hand-report}.png
store figgie "$tmp"/figgie/{home-night,market-night,reveal-night,report-prices}.png
store pool "$tmp"/pool/{mid-aim,break-rolling,locker-cue,locker-table}.png
[ "$(wc -c < "$out/hero.png")" -lt 300000 ] || { echo "hero.png is over 300 KB" >&2; exit 1; }
