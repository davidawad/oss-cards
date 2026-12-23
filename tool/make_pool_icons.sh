#!/usr/bin/env bash
# Draws OSS Pool's launcher icons and puts them where Android, iOS and macOS look.
# Needs flutter and sips (macOS). Run from anywhere: tool/make_pool_icons.sh
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
(cd apps/pool && ICONS=$tmp flutter test test/icons_test.dart >/dev/null)
app=apps/pool
res=$app/android/app/src/main/res
mkdir -p "$res/drawable-nodpi"
for v in eight chalk felt neon; do cp "$tmp/fg-$v.png" "$res/drawable-nodpi/art_$v.png"; done
cp "$tmp/mono.png" "$res/drawable-nodpi/art_mono.png"
# Older launchers that cannot draw an adaptive icon.
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  sips -z "${d#*:}" "${d#*:}" "$tmp/icon-eight.png" --out "$res/mipmap-${d%%:*}/ic_launcher.png" >/dev/null
done
ios=$app/ios/Runner/Assets.xcassets/AppIcon.appiconset
python3 - "$ios" "$tmp" <<'PY'
import json, subprocess, sys
dirp, tmp = sys.argv[1:]
for im in json.load(open(f"{dirp}/Contents.json"))["images"]:
    w = float(im["size"].split("x")[0]) * int(im["scale"].rstrip("x"))
    subprocess.run(["sips", "-z", str(round(w)), str(round(w)), f"{tmp}/icon-eight.png", "--out", f"{dirp}/{im['filename']}"], check=True, capture_output=True)
PY
mac=$app/macos/Runner/Assets.xcassets/AppIcon.appiconset
python3 - "$mac" "$tmp" <<'PY'
import json, subprocess, sys
dirp, tmp = sys.argv[1:]
for im in json.load(open(f"{dirp}/Contents.json"))["images"]:
    w = float(im["size"].split("x")[0]) * int(im["scale"].rstrip("x"))
    subprocess.run(["sips", "-z", str(round(w)), str(round(w)), f"{tmp}/icon-eight.png", "--out", f"{dirp}/{im['filename']}"], check=True, capture_output=True)
PY
mkdir -p apps/pool/fastlane/metadata/android/en-US/images
sips -z 512 512 "$tmp/icon-eight.png" --out apps/pool/fastlane/metadata/android/en-US/images/icon.png >/dev/null
echo "icons written"
