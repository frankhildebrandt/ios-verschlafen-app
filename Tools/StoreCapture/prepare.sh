#!/bin/bash
# Build the app in a temporary directory. The store archive uses the unmodified
# Xcode target, which never contains the preview entry point or sensor fixtures.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $# != 3 ]]; then
    echo "Usage: $0 <empty staging directory> <simulator UDID> <derived data directory>" >&2
    exit 64
fi
stage="$1"
device="$2"
derived="$3"
mkdir -p "$stage"
if [[ -n "$(ls -A "$stage")" ]]; then
    echo "The staging directory must be empty. Choose a new temporary directory." >&2
    exit 64
fi
stage="$(cd "$stage" && pwd -P)"
for project in Config Tests Verschlafen Verschlafen.xcodeproj; do
    ditto "$project" "$stage/$project"
done
cp Tools/StoreCapture/StoreScenes.swift "$stage/Verschlafen/VerschlafenApp.swift"
python3 - "$stage" <<'PY'
from pathlib import Path
import sys
path=Path(sys.argv[1])/'Verschlafen/System/Movement.swift'
s=path.read_text()
needle='        if start != date { count = 0 }'
assert s.count(needle) == 1
s=s.replace(needle, '''        if StoreScenes.scene == "steps" {
            count = 73
            issue = nil
            return
        }
'''+needle)
path.write_text(s)
PY
xcodebuild -project "$stage/Verschlafen.xcodeproj" -scheme Verschlafen \
    -configuration Debug -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath "$derived" PRODUCT_BUNDLE_IDENTIFIER=io.hildebrandt.verschlafen.storepreview \
    build
