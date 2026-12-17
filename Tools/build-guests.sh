#!/bin/bash
set -euo pipefail
# Device outputs are unsigned inputs for the host's guest signer, not App Store IPAs.
ROOT="$(git rev-parse --show-toplevel)"
SDK="${1:-iphoneos}"
case "$SDK" in iphoneos|iphonesimulator) ;; *) echo 'Use iphoneos or iphonesimulator' >&2; exit 2;; esac
xcodegen generate --spec "$ROOT/GuestExamples/project.yml"
DEST="$ROOT/.amp/in/GuestBuild"
OUT="$ROOT/.amp/in/guest-ipas/$SDK"
mkdir -p "$OUT"
for APP in PocketTally PackLight; do
  xcodebuild -project "$ROOT/GuestExamples/MiniportGuests.xcodeproj" -scheme "$APP" \
    -configuration Debug -sdk "$SDK" -derivedDataPath "$DEST" CODE_SIGNING_ALLOWED=NO build
  STAGE="$(mktemp -d)"
  mkdir "$STAGE/Payload"
  ditto "$DEST/Build/Products/Debug-$SDK/$APP.app" "$STAGE/Payload/$APP.app"
  ditto -c -k --keepParent "$STAGE/Payload" "$OUT/$APP.ipa"
  rm -r "$STAGE"
done
echo "Guest IPA inputs: $OUT"
