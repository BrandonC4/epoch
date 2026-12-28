#!/bin/bash
# End-to-end test on a booted simulator, against the local backend.
#   ./tool/e2e.sh <simulator id>              the test alone
#   ./tool/e2e.sh <simulator id> --pictures   also saves each screen to build/screens (slower)
#   PICTURES_FROM=17 ./tool/e2e.sh <simulator id> --pictures   only from picture 17 on
set -uo pipefail
cd "$(dirname "$0")/.."
DEV=${1:?simulator id required}; OUT=build/screens; PICTURES=false
[ "${2:-}" = "--pictures" ] && PICTURES=true && mkdir -p "$OUT"
flutter test integration_test/genesis_test.dart -d "$DEV" --dart-define-from-file=env/local.json --dart-define=PICTURES=$PICTURES --dart-define=PICTURES_FROM=${PICTURES_FROM:-} 2>&1 | while IFS= read -r line; do
  case "$line" in
    *SHOT:*) xcrun simctl io "$DEV" screenshot "$OUT/${line##*SHOT:}.png" >/dev/null 2>&1 ;;
    *) echo "$line" ;;
  esac
done
exit "${PIPESTATUS[0]}"
