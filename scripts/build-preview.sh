#!/bin/zsh
# Build an independent, local-only preview. Never install or reuse the main data store.
set -euo pipefail
cd "$(dirname "$0")/.."
export STUDYTIMER_BUILD_ROOT="${STUDYTIMER_BUILD_ROOT:-${TMPDIR:-/tmp}/StudyTimer-preview-build-${UID}}"
./scripts/build-app.sh
preview="$PWD/dist/StudyTimer-0.3.1-Preview.app"
data="$PWD/.runtime/preview-031"
mkdir -p dist "$data"
ditto "$STUDYTIMER_BUILD_ROOT/StudyTimer.app" "$preview"
info="$preview/Contents/Info.plist"
identifier=local.harry64.studytimer.preview031
plutil -replace CFBundleIdentifier -string "$identifier" "$info"
plutil -replace CFBundleDisplayName -string "StudyTimer Preview" "$info"
plutil -insert StudyTimerVerificationDirectory -string "$data" "$info"
plutil -insert StudyTimerDemo -bool true "$info"
for strings in "$preview"/Contents/Resources/*.lproj/InfoPlist.strings; do
  printf '"CFBundleName" = "StudyTimer Preview";\n"CFBundleDisplayName" = "StudyTimer Preview";\n' > "$strings"
done
codesign --force --sign - --identifier "$identifier" "$preview"
codesign --verify --strict "$preview"
python3 scripts/preview-data.py "$data"
echo "$preview"
