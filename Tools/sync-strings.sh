#!/bin/bash
# Adds new UI strings from the app and the kit to the string catalog and marks
# the ones no longer in the source as stale. Xcode syncs a catalog only from its
# editor, and never with a package's strings.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=Portfox
CATALOG="App/$APP/Resources/Localizable.xcstrings"
DERIVED=build/strings
INTERMEDIATES="$DERIVED/Build/Intermediates.noindex/$APP.build/Debug"

# The setting reaches the kit only from the command line. A clean build, because
# an incremental one keeps the strings of files that were renamed or deleted.
xcodebuild -project "$APP.xcodeproj" -scheme "$APP" -configuration Debug \
    -derivedDataPath "$DERIVED" SWIFT_EMIT_LOC_STRINGS=YES -quiet clean build

args=()
while IFS= read -r file; do
    args+=(--stringsdata "$file")
done < <(find "$INTERMEDIATES/$APP.build" "$INTERMEDIATES/${APP}Kit"*.build -name '*.stringsdata' -path '*arm64*')
[ "${#args[@]}" -gt 0 ] || { echo "no .stringsdata found in $INTERMEDIATES" >&2; exit 1; }

xcrun xcstringstool sync "$CATALOG" "${args[@]}"
