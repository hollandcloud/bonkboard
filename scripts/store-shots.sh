#!/bin/bash
# usage: store-shots.sh <output dir> <bundle id> <dir of sample audio>
set -euo pipefail
OUT=$1; BUNDLE=$2; AUDIO=$3
XC=(xcodebuild -project BonkBoard.xcodeproj -scheme BonkBoard -derivedDataPath "$OUT/DerivedData")
udid() { xcrun simctl list devices available | grep -m1 "$1 (" | sed -E 's/.*\(([-0-9A-F]{36})\).*/\1/'; }
rm -rf "$OUT/store"; mkdir -p "$OUT/store"
for pair in "iPhone 18 Pro Max:iphone-6.9" "iPad Pro 13-inch:ipad-13"; do
  name=${pair%%:*}; label=${pair##*:}; sim=$(udid "$name")
  [ -n "$sim" ] || { echo "no simulator named $name"; exit 1; }
  "${XC[@]}" build-for-testing -destination "id=$sim" CODE_SIGNING_ALLOWED=NO >/dev/null
  xcrun simctl bootstatus "$sim" -b >/dev/null
  xcrun simctl status_bar "$sim" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  xcrun simctl install "$sim" "$OUT/DerivedData/Build/Products/Debug-iphonesimulator/BonkBoard.app"
  python3 -I scripts/seed-simulator.py "$(xcrun simctl get_app_container "$sim" "$BUNDLE" data)/Documents" "$AUDIO" --store
  rm -rf "$OUT/store-$label.xcresult"
  TEST_RUNNER_STORE_SHOTS=1 "${XC[@]}" test-without-building -destination "id=$sim" -only-testing:BonkBoardUITests/StoreScreenshots \
    -resultBundlePath "$OUT/store-$label.xcresult" 2>&1 | grep -E 'error:|Executed|TEST EXECUTE' | sort -u | tail -3
  xcrun xcresulttool export attachments --path "$OUT/store-$label.xcresult" --output-path "$OUT/store/$label-raw" >/dev/null
  python3 -I - "$OUT/store/$label-raw" "$OUT/store/$label" <<'PY'
import json, os, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
for t in json.load(open(raw + "/manifest.json")):
    for a in t.get("attachments", []):
        n = a.get("suggestedHumanReadableName", "").split("_")[0]
        if n[:1].isdigit(): shutil.copy(os.path.join(raw, a["exportedFileName"]), os.path.join(out, n + ".png"))
PY
  rm -rf "$OUT/store/$label-raw"
  xcrun simctl status_bar "$sim" clear
done
for f in "$OUT"/store/*/*.png; do printf '%s %s\n' "$(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/{printf "%s ", $2}')" "${f#$OUT/store/}"; done
