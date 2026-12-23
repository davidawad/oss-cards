#!/usr/bin/env bash
# Cuts a release of one app: `tool/release.sh poker 0.2.0 "What changed"`.
# Raises the version, runs every test, builds, commits and tags. Pushes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?poker or figgie} version=${2:?a version, such as 0.2.0} notes=${3:?what changed, up to 500 characters}
pubspec=apps/$app/pubspec.yaml
[ -f "$pubspec" ] || { echo "no app called $app" >&2; exit 1; }
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must look like 0.2.0" >&2; exit 1; }
[ "${#notes}" -le 500 ] || { echo "notes are over 500 characters" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "commit your work first" >&2; exit 1; }
tag=$app-v$version
! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "$tag exists" >&2; exit 1; }

code=$(( $(sed -nE 's/^version: .*\+([0-9]+)$/\1/p' "$pubspec") + 1 ))
sed -i.bak -E "s/^version: .*/version: $version+$code/" "$pubspec" && rm "$pubspec.bak"
printf '%s\n' "$notes" > "apps/$app/fastlane/metadata/android/en-US/changelogs/$code.txt"
undo() { git checkout -q -- "$pubspec"; rm -f "apps/$app/fastlane/metadata/android/en-US/changelogs/$code.txt"; echo "stopped: nothing was tagged" >&2; }
trap undo ERR
trap 'undo; exit 130' INT TERM

just test
just apk "$app"
trap - ERR INT TERM
git add "$pubspec" "apps/$app/fastlane"
git commit -qm "release($app): $version"
git tag -a "$tag" -m "$notes"
echo "$tag is ready (version code $code). Next: tool/public_tree.sh $tag DIR"
