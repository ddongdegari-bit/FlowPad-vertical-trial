set -euo pipefail
cd ios
if [[ $1 == build ]]; then
  xcodebuild -project OpenPad.xcodeproj -scheme OpenPad -configuration Debug -destination 'generic/platform=iOS Simulator' ARCHS="$(uname -m)" -derivedDataPath "$RUNNER_TEMP/SD" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES build 2>&1 | tee "$RUNNER_TEMP/sim.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'
  exit 0
fi
if [[ $1 == boot ]]; then
  device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; rows=json.load(sys.stdin)["devices"];print(next(d["udid"] for key in sorted(rows,key=lambda k: "iOS-18" not in k) if "iOS-" in key for d in sorted(rows[key],key=lambda d:"13-inch" not in d["name"]) if "iPad" in d["name"]))')
  echo "PAD_SIM=$device" >> "$GITHUB_ENV"
  xcrun simctl bootstatus "$device" -b
  exit 0
fi
device="$PAD_SIM"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl install "$device" "$RUNNER_TEMP/SD/Build/Products/Debug-iphonesimulator/FlowPad.app"
id=app.flowpad.vertical
xcrun simctl launch "$device" "$id" -SpeedRejoin
file="$(xcrun simctl get_app_container "$device" "$id" data)/Documents/rejoin.json"
for n in $(seq 1 100); do
  if [ -f "$file" ]; then
    python3 -c 'import json,sys;r=json.load(open(sys.argv[1]));print(r);assert len(r)==10 and all(r.values())' "$file"
    exit
  fi
  sleep 1
done
exit 1
